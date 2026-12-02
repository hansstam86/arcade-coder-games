import Foundation
import ArcadeKit

/// Chain Reaction vs the Mac on an 8x8 field centred on the 12x12 board.
/// Drop an orb on an empty or your own cell. A cell holding as many orbs as it has
/// neighbours (corner 2, edge 3, middle 4) explodes into its neighbours and
/// converts them. Wipe out the other colour to win. The border shows whose turn it is.
final class ChainReaction: Game {
    override var title: String { "Chain Reaction" }
    override var hint: String { "Cyan is you. Press one of your pads to add an orb. A full pad explodes into its neighbours and turns them cyan. Turn every magenta pad cyan to win." }
    override var restartDelay: Double { 0.1 }

    static let n = 8, off = 2, cells = 64
    static let you = RGB(0, 200, 255), ai = RGB(255, 0, 180)

    struct Grid {
        var owner = [Int](repeating: 0, count: ChainReaction.cells)
        var count = [Int](repeating: 0, count: ChainReaction.cells)

        static func neighbors(_ i: Int) -> [Int] {
            let x = i % n, y = i / n
            var out: [Int] = []
            if x > 0 { out.append(i - 1) }
            if x < n - 1 { out.append(i + 1) }
            if y > 0 { out.append(i - n) }
            if y < n - 1 { out.append(i + n) }
            return out
        }
        static let crit: [Int] = (0..<cells).map { neighbors($0).count }

        func orbs(_ p: Int) -> Int { (0..<ChainReaction.cells).reduce(0) { $0 + (owner[$1] == p ? count[$1] : 0) } }

        mutating func place(_ p: Int, _ i: Int) { owner[i] = p; count[i] += 1 }

        /// Explode every full cell at once; returns the cells that exploded.
        mutating func wave() -> [Int] {
            let ex = (0..<ChainReaction.cells).filter { count[$0] >= Self.crit[$0] }
            for i in ex {
                let o = owner[i]
                count[i] -= Self.crit[i]
                if count[i] == 0 { owner[i] = 0 }
                for nb in Self.neighbors(i) { count[nb] += 1; owner[nb] = o }
            }
            return ex
        }
    }

    enum Phase { case idle, cascading, ai, over }

    var grid = Grid()
    var phase = Phase.idle
    var turn = 1, moves = 0, winner = 0, waves = 0
    var flash: [Int] = []
    var clock = 0.0
    var overAt = Date()

    func eliminated() -> Int? {  // returns the winner if one colour is wiped out
        guard moves >= 2 else { return nil }
        if grid.orbs(1) == 0 { return 2 }
        if grid.orbs(2) == 0 { return 1 }
        return nil
    }

    func finish(_ w: Int) { winner = w; phase = .over; overAt = Date(); flash = [] }

    override func onPress(_ x: Int, _ y: Int) {
        let cx = x - Self.off, cy = y - Self.off
        guard phase == .idle, cx >= 0, cx < Self.n, cy >= 0, cy < Self.n else { return }
        let i = cy * Self.n + cx
        guard grid.owner[i] == 0 || grid.owner[i] == 1 else { return }
        grid.place(1, i); moves += 1; waves = 0; clock = 0.25
        phase = .cascading
    }

    func endMove() {
        flash = []
        if let w = eliminated() { finish(w); return }
        turn = 3 - turn
        phase = turn == 2 ? .ai : .idle
        clock = 0
    }

    func aiMove() {
        var best: (score: Double, idx: Int)? = nil
        for i in 0..<Self.cells where grid.owner[i] == 0 || grid.owner[i] == 2 {
            var g = grid
            g.place(2, i)
            var w = 0
            while !g.wave().isEmpty, w < 300 {
                w += 1
                if g.orbs(1) == 0 { break }
            }
            var score = Double(g.orbs(2) - g.orbs(1)) + Double.random(in: 0..<1.5)
            if g.orbs(1) == 0 { score = 1000 }
            if best == nil || score > best!.score { best = (score, i) }
        }
        guard let b = best else { endMove(); return }
        grid.place(2, b.idx); moves += 1; waves = 0; clock = 0.25
        phase = .cascading
    }

    override func update(_ dt: Double) {
        clock += dt
        switch phase {
        case .cascading where clock >= 0.25:
            clock = 0
            flash = grid.wave()
            waves += 1
            if flash.isEmpty || waves > 300 { endMove() }
            else if let w = eliminated() { finish(w) }
        case .ai where clock >= 0.7:
            aiMove()
        case .over where Date().timeIntervalSince(overAt) > 3:
            end()
        default: break
        }
    }

    static func shade(_ c: RGB, _ f: Double) -> RGB {
        let g = pow(f, 0.45)  // lift the low end: LEDs look far dimmer than their raw value
        return RGB(UInt8(Double(c.r) * g), UInt8(Double(c.g) * g), UInt8(Double(c.b) * g))
    }

    override func draw(_ s: inout Screen) {
        s.clear()
        let t = Date().timeIntervalSinceReferenceDate
        let pulse = 0.75 + 0.25 * (sin(t * 5) + 1) / 2
        let color: (Int) -> RGB = { $0 == 1 ? Self.you : Self.ai }

        if phase == .over {
            let c = Self.shade(color(winner), 0.6 + 0.4 * (sin(t * 6) + 1) / 2)
            for i in 0..<Proto.n { s.px[i] = c }
            return
        }
        // border: whose turn it is
        let ring = Self.shade(color(turn), pulse)
        for k in 0..<Proto.w {
            s.set(k, 0, ring); s.set(k, 11, ring); s.set(0, k, ring); s.set(11, k, ring)
        }
        let level: [Double] = [0, 0.55, 0.8, 1.0, 1.0]
        for i in 0..<Self.cells {
            let x = i % Self.n + Self.off, y = i / Self.n + Self.off
            if flash.contains(i) { s.set(x, y, RGB(255, 255, 255)); continue }
            if grid.owner[i] != 0 {
                s.set(x, y, Self.shade(color(grid.owner[i]), level[min(grid.count[i], 4)]))
            } else {
                s.set(x, y, RGB(20, 20, 40))
            }
        }
    }
}
