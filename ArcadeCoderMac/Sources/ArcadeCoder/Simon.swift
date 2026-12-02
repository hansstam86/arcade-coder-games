import Foundation
import ArcadeKit

/// Simon: watch the colours light up, then repeat them in the same order.
final class Simon: Game {
    override var title: String { "Simon" }
    override var hint: String {
        "Watch the colours light up, then press them in the same order. Each round adds one more. The white dots in the middle count your rounds."
    }
    override var restartDelay: Double { 0.1 }

    // 0 = top-left red, 1 = top-right green, 2 = bottom-left yellow, 3 = bottom-right blue
    static let colors = [RGB(255, 0, 0), RGB(0, 230, 0), RGB(255, 210, 0), RGB(0, 90, 255)]
    static let origins = [(0, 0), (7, 0), (0, 7), (7, 7)]  // each quadrant is 5x5; the 2-wide cross between holds the score

    enum Phase { case intro, showing, input, pause, over }
    var phase = Phase.intro
    var seq: [Int] = []
    var showIdx = 0, inputIdx = 0
    var lit: Int? = nil
    var clock = 0.0
    var showOn = false
    var overAt = Date()

    var rounds: Int { max(0, seq.count - 1) }
    override var score: Int? { rounds }
    override var scoreLabel: String { "Rounds" }
    var stepOn: Double { max(0.3, 0.6 - 0.02 * Double(seq.count)) }

    override func start() { seq = [Int.random(in: 0..<4)]; phase = .intro; clock = 0 }

    func quadrant(_ x: Int, _ y: Int) -> Int? {
        guard x <= 4 || x >= 7, y <= 4 || y >= 7 else { return nil }
        return (y >= 7 ? 2 : 0) + (x >= 7 ? 1 : 0)
    }

    override func onPress(_ x: Int, _ y: Int) {
        guard phase == .input, let q = quadrant(x, y) else { return }
        if q != seq[inputIdx] { phase = .over; overAt = Date(); lit = nil; return }
        lit = q; clock = 0
        inputIdx += 1
        if inputIdx == seq.count { phase = .pause; clock = -0.2 }
    }

    override func update(_ dt: Double) {
        clock += dt
        switch phase {
        case .intro where clock >= 1.0:
            phase = .showing; showIdx = 0; showOn = false; clock = 0
        case .showing:
            if !showOn, clock >= 0.3 { showOn = true; lit = seq[showIdx]; clock = 0 }
            else if showOn, clock >= stepOn {
                showOn = false; lit = nil; clock = 0; showIdx += 1
                if showIdx == seq.count { phase = .input; inputIdx = 0 }
            }
        case .input:
            if lit != nil, clock >= 0.3 { lit = nil }  // press feedback
        case .pause where clock >= 0.7:
            lit = nil; seq.append(Int.random(in: 0..<4))
            phase = .showing; showIdx = 0; showOn = false; clock = 0
        case .over where Date().timeIntervalSince(overAt) > 3: end()
        default: break
        }
        if phase == .pause, lit != nil, clock >= 0.3 { lit = nil }
    }

    override func draw(_ s: inout Screen) {
        s.clear()
        let t = Date().timeIntervalSinceReferenceDate
        for q in 0..<4 {
            let c = Self.colors[q]
            let color: RGB
            if phase == .over {
                color = (sin(t * 8) > 0) ? RGB(255, 0, 0) : RGB(70, 0, 0)
            } else if lit == q {
                color = RGB(UInt8(min(255, Int(c.r) + 90)), UInt8(min(255, Int(c.g) + 90)), UInt8(min(255, Int(c.b) + 90)))
            } else {
                color = RGB(c.r / 5, c.g / 5, c.b / 5)  // dim until it lights up
            }
            let (ox, oy) = Self.origins[q]
            for dy in 0..<5 { for dx in 0..<5 { s.set(ox + dx, oy + dy, color) } }
        }
        for k in 0..<min(rounds, 24) { s.set(5 + k % 2, k / 2, RGB(255, 255, 255)) }
    }
}
