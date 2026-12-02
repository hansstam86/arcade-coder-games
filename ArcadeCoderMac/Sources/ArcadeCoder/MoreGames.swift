import Foundation
import ArcadeKit

let palette6: [RGB] = [
    RGB(255, 0, 0), RGB(255, 120, 0), RGB(255, 230, 0),
    RGB(0, 220, 60), RGB(0, 120, 255), RGB(200, 0, 255),
]

/// Shared round handling: a finish state, a celebration, and auto-restart.
class Round: Anim {
    var overAt: Date?
    var isOver: Bool { overAt != nil }
    func finish() { if overAt == nil { overAt = Date() } }
    func tickOver(after: Double = 3) { if let t = overAt, Date().timeIntervalSince(t) > after { end() } }
    override func update(_ dt: Double) { t += min(dt, 0.2) }  // games run in real time, not on the speed slider
    func rainbowFill(_ s: inout Screen) {
        for y in 0..<Proto.h { for x in 0..<Proto.w { s.set(x, y, hsv(t * 0.6 + Double(x + y) / 12)) } }
    }
    func redFlash(_ s: inout Screen) {
        let c: RGB = sin(t * 9) > 0 ? RGB(255, 0, 0) : RGB(80, 0, 0)
        for i in 0..<Proto.n { s.px[i] = c }
    }
}

// MARK: - Whack-a-Mole

final class WhackAMole: Round {
    override var title: String { "Whack-a-Mole" }
    override var hint: String {
        "Colourful moles pop up. Press them before they hide! 45 seconds. The bar along the bottom is your time. Your score shows as lit pads at the end."
    }
    struct Mole { var cell: Int; var hue: Double; var born: Double; var life: Double; var hitAt: Double? }
    static let cols = 6, rows = 5, total = 45.0
    var moles: [Mole] = []
    var hits = 0, elapsed = 0.0, nextSpawn = 0.6
    override var score: Int? { hits }

    override func onPress(_ x: Int, _ y: Int) {
        guard !isOver, y < Self.rows * 2 else { return }
        let cell = (y / 2) * Self.cols + x / 2
        if let i = moles.firstIndex(where: { $0.cell == cell && $0.hitAt == nil }) { moles[i].hitAt = elapsed; hits += 1 }
    }

    override func update(_ dt: Double) {
        super.update(dt)
        guard !isOver else { tickOver(after: 4); return }
        let d = min(dt, 0.2)
        elapsed += d
        if elapsed >= Self.total { moles = []; finish(); return }
        moles.removeAll { m in
            if let h = m.hitAt { return elapsed - h > 0.25 }
            return elapsed - m.born > m.life
        }
        nextSpawn -= d
        if nextSpawn <= 0, moles.filter({ $0.hitAt == nil }).count < 3 {
            let free = (0..<(Self.cols * Self.rows)).filter { c in !moles.contains { $0.cell == c } }
            if let cell = free.randomElement() {
                moles.append(Mole(cell: cell, hue: .random(in: 0..<1), born: elapsed, life: max(0.7, 1.5 - elapsed * 0.018), hitAt: nil))
            }
            nextSpawn = max(0.35, 0.9 - elapsed * 0.012)
        }
    }

    override func draw(_ s: inout Screen) {
        s.clear()
        if isOver {
            for i in 0..<min(hits, Proto.n) { s.px[i] = hsv(Double(i) / 144 + t * 0.2) }
            return
        }
        for cy in 0..<Self.rows { for cx in 0..<Self.cols {
            let dirt = (cx + cy) % 2 == 0 ? RGB(45, 28, 12) : RGB(60, 38, 16)
            for dy in 0..<2 { for dx in 0..<2 { s.set(cx * 2 + dx, cy * 2 + dy, dirt) } }
        } }
        for m in moles {
            var c = hsv(m.hue)
            if let h = m.hitAt { let k = max(0, 1 - (elapsed - h) / 0.25); c = RGB(UInt8(Double(c.r) * (1 - k) + 255 * k), UInt8(Double(c.g) * (1 - k) + 255 * k), UInt8(Double(c.b) * (1 - k) + 255 * k)) }
            let cx = m.cell % Self.cols, cy = m.cell / Self.cols
            for dy in 0..<2 { for dx in 0..<2 { s.set(cx * 2 + dx, cy * 2 + dy, c) } }
        }
        let remaining = max(0, 1 - elapsed / Self.total)
        for x in 0..<Int((remaining * 12).rounded(.up)) { s.set(x, 11, hsv(0.33 * remaining)) }
    }
}

// MARK: - Colour Flood

final class ColourFlood: Round {
    override var title: String { "Colour Flood" }
    override var hint: String {
        "Make the whole square one colour! Press any pad: the blob in the top-left corner changes to that pad's colour and swallows touching pads of the same colour. You have 22 moves. The border shows moves left."
    }
    static let n = 10, limit = 22
    var grid: [Int] = []
    var moves = 0, won = false
    override var score: Int? { moves }
    override var finalScore: Int? { won ? moves : nil }
    override var lowerIsBetter: Bool { true }
    override var scoreLabel: String { "Moves" }
    static let border: [(Int, Int)] = {
        var b: [(Int, Int)] = []
        for x in 0..<12 { b.append((x, 0)) }
        for y in 1..<12 { b.append((11, y)) }
        for x in stride(from: 10, through: 0, by: -1) { b.append((x, 11)) }
        for y in stride(from: 10, through: 1, by: -1) { b.append((0, y)) }
        return b
    }()

    override func start() { grid = (0..<(Self.n * Self.n)).map { _ in Int.random(in: 0..<6) } }

    func region() -> [Int] {
        let target = grid[0]
        var seen = Set([0]), stack = [0]
        while let c = stack.popLast() {
            let x = c % Self.n, y = c / Self.n
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && nx < Self.n && ny >= 0 && ny < Self.n {
                let i = ny * Self.n + nx
                if grid[i] == target, !seen.contains(i) { seen.insert(i); stack.append(i) }
            }
        }
        return Array(seen)
    }

    override func onPress(_ x: Int, _ y: Int) {
        let cx = x - 1, cy = y - 1
        guard !isOver, cx >= 0, cx < Self.n, cy >= 0, cy < Self.n else { return }
        let colour = grid[cy * Self.n + cx]
        guard colour != grid[0] else { return }
        for i in region() { grid[i] = colour }
        moves += 1
        if grid.allSatisfy({ $0 == grid[0] }) { won = true; finish() } else if moves >= Self.limit { finish() }
    }

    override func update(_ dt: Double) { super.update(dt); tickOver() }

    override func draw(_ s: inout Screen) {
        if isOver { if won { rainbowFill(&s) } else { redFlash(&s) }; return }
        s.clear()
        for cy in 0..<Self.n { for cx in 0..<Self.n { s.set(cx + 1, cy + 1, palette6[grid[cy * Self.n + cx]]) } }
        let frac = Double(Self.limit - moves) / Double(Self.limit)
        let lit = Int((frac * Double(Self.border.count)).rounded(.up))
        for (i, p) in Self.border.enumerated() { s.set(p.0, p.1, i < lit ? hsv(0.33 * frac, 1, 1) : RGB(18, 18, 22)) }
    }
}

// MARK: - Memory Match

final class MemoryMatch: Round {
    override var title: String { "Memory Match" }
    override var hint: String {
        "Find the matching colour pairs. Press a card to flip it, then another. Matches stay lit; a mismatch flips back. Match all 8 pairs to win."
    }
    static let colors: [RGB] = [RGB(255, 0, 0), RGB(255, 130, 0), RGB(255, 230, 0), RGB(0, 220, 60),
                                RGB(0, 220, 220), RGB(0, 90, 255), RGB(220, 0, 255), RGB(255, 255, 255)]
    var faces: [Int] = []
    var up = [Bool](repeating: false, count: 16), matched = [Bool](repeating: false, count: 16)
    var first: Int?
    var mismatch: (a: Int, b: Int, at: Date)?
    var turns = 0
    override var score: Int? { turns }
    override var lowerIsBetter: Bool { true }
    override var scoreLabel: String { "Turns" }

    override func start() { faces = (Array(0..<8) + Array(0..<8)).shuffled() }

    override func onPress(_ x: Int, _ y: Int) {
        guard !isOver, mismatch == nil, x % 3 < 2, y % 3 < 2, x / 3 < 4, y / 3 < 4 else { return }
        let i = (y / 3) * 4 + x / 3
        guard !up[i], !matched[i] else { return }
        up[i] = true
        if let f = first {
            first = nil; turns += 1
            if faces[f] == faces[i] {
                matched[f] = true; matched[i] = true
                if matched.allSatisfy({ $0 }) { finish() }
            } else { mismatch = (f, i, Date()) }
        } else { first = i }
    }

    override func update(_ dt: Double) {
        super.update(dt)
        if let m = mismatch, Date().timeIntervalSince(m.at) > 0.9 { up[m.a] = false; up[m.b] = false; mismatch = nil }
        tickOver()
    }

    override func draw(_ s: inout Screen) {
        if isOver { rainbowFill(&s); return }
        s.px = [RGB](repeating: RGB(5, 5, 12), count: Proto.n)
        for i in 0..<16 {
            let ox = (i % 4) * 3, oy = (i / 4) * 3
            for dy in 0..<2 { for dx in 0..<2 {
                let c: RGB
                if up[i] || matched[i] { c = Self.colors[faces[i]] }
                else { c = (dx == 0 && dy == 0) ? RGB(90, 90, 190) : RGB(45, 45, 110) }
                s.set(ox + dx, oy + dy, c)
            } }
        }
    }
}

// MARK: - Snake

final class Snake: Round {
    override var title: String { "Snake" }
    override var hint: String {
        "Press where you want the snake to go (or use the arrow keys in the window). Eat the pink pulsing food to grow. It wraps around the edges. Don't bite yourself!"
    }
    var body: [(Int, Int)] = []
    var dir = (1, 0), pending = (1, 0)
    var food = (8, 6)
    var clock = 0.0
    override var score: Int? { body.count - 3 }
    override var scoreLabel: String { "Length" }

    override func start() {
        body = [(3, 6), (4, 6), (5, 6)]; dir = (1, 0); pending = dir; placeFood()
    }

    func placeFood() {
        let free = (0..<Proto.n).map { ($0 % Proto.w, $0 / Proto.w) }.filter { c in !body.contains { $0 == c } }
        food = free.randomElement() ?? (0, 0)
    }

    override func onPress(_ x: Int, _ y: Int) {
        guard !isOver, let head = body.last else { return }
        let dx = x - head.0, dy = y - head.1
        guard dx != 0 || dy != 0 else { return }
        let nd = abs(dx) >= abs(dy) ? (dx > 0 ? 1 : -1, 0) : (0, dy > 0 ? 1 : -1)
        if nd != (-dir.0, -dir.1) { pending = nd }
    }

    override func onKey(_ key: GameKey) -> Bool {
        guard !isOver else { return false }
        let nd: (Int, Int)
        switch key {
        case .up: nd = (0, -1)
        case .down: nd = (0, 1)
        case .left: nd = (-1, 0)
        case .right: nd = (1, 0)
        case .action: return false
        }
        if nd != (-dir.0, -dir.1) { pending = nd }
        return true
    }

    var interval: Double { max(0.2, 0.38 - 0.012 * Double(body.count)) }

    override func update(_ dt: Double) {
        super.update(dt)
        guard !isOver else { tickOver(after: 2.5); return }
        clock += min(dt, 0.2)
        guard clock >= interval else { return }
        clock = 0
        dir = pending
        let head = body.last!
        let nh = ((head.0 + dir.0 + Proto.w) % Proto.w, (head.1 + dir.1 + Proto.h) % Proto.h)
        let eating = nh == food
        let bodyToCheck = eating ? body : Array(body.dropFirst())
        if bodyToCheck.contains(where: { $0 == nh }) { finish(); return }
        body.append(nh)
        if eating { placeFood() } else { body.removeFirst() }
    }

    override func draw(_ s: inout Screen) {
        s.clear(RGB(0, 0, 8))
        if isOver {
            let c: RGB = sin(t * 9) > 0 ? RGB(255, 0, 0) : RGB(90, 0, 0)
            for p in body { s.set(p.0, p.1, c) }
            return
        }
        let pulse = 0.55 + 0.45 * (sin(t * 6) + 1) / 2
        s.set(food.0, food.1, RGB(UInt8(255 * pulse), UInt8(40 * pulse), UInt8(170 * pulse)))
        for (i, p) in body.enumerated() {
            let isHead = i == body.count - 1
            s.set(p.0, p.1, isHead ? RGB(255, 255, 255) : hsv(0.33 + Double(body.count - i) * 0.045 + t * 0.1))
        }
    }
}

// MARK: - Breakout

final class Breakout: Round {
    override var title: String { "Breakout" }
    override var hint: String {
        "Press anywhere (or use the arrow keys in the window) to move the paddle to that column and bounce the ball into the bricks. Clear every brick to win. You have 3 lives (the white dots at the top left)."
    }
    var bricks = [Bool](repeating: true, count: 12 * 4)  // rows y = 1...4
    var px = 5.0
    var bx = 5.0, by = 10.0, vx = 0.0, vy = 0.0
    var lives = 3, broken = 0
    var serveAt = 0.0
    var won = false
    override var score: Int? { broken }
    override var scoreLabel: String { "Bricks" }

    var speed: Double { min(9, 5 + 0.12 * Double(broken)) }
    static let rowColors = [RGB(255, 0, 0), RGB(255, 130, 0), RGB(255, 230, 0), RGB(0, 220, 60)]

    override func start() { serve() }

    func serve() {
        bx = px; by = 10.4
        vx = 0; vy = 0
        serveAt = t + 1.0
    }

    override func onPress(_ x: Int, _ y: Int) {
        guard !isOver else { return }
        px = min(10, max(1, Double(x)))
    }

    override func onKey(_ key: GameKey) -> Bool {
        guard !isOver else { return false }
        switch key {
        case .left: px = max(1, px - 1)
        case .right: px = min(10, px + 1)
        default: return false
        }
        return true
    }

    func launch() {
        let sp = speed, a = Double.random(in: 0.25...0.6) * (Bool.random() ? 1 : -1)
        vx = sp * a; vy = -(sp * sp - vx * vx).squareRoot()
    }

    func brick(_ x: Double, _ y: Double) -> Int? {
        let cx = Int(floor(x)), cy = Int(floor(y))
        guard cx >= 0, cx < 12, cy >= 1, cy <= 4 else { return nil }
        let i = (cy - 1) * 12 + cx
        return bricks[i] ? i : nil
    }

    override func update(_ dt: Double) {
        super.update(dt)
        guard !isOver else { tickOver(); return }
        if vy == 0 && vx == 0 {
            bx = px
            if t >= serveAt { launch() }
            return
        }
        let d = min(dt, 0.1), steps = max(1, Int((speed * d / 0.1).rounded(.up))), h = d / Double(steps)
        for _ in 0..<steps {
            var nx = bx + vx * h
            if nx < 0 { nx = 0; vx = abs(vx) }
            if nx >= 11.99 { nx = 11.99; vx = -abs(vx) }
            if let i = brick(nx, by) { bricks[i] = false; broken += 1; vx = -vx; nx = bx }
            bx = nx
            var ny = by + vy * h
            if ny < 0 { ny = 0; vy = abs(vy) }
            if let i = brick(bx, ny) { bricks[i] = false; broken += 1; vy = -vy; ny = by }
            if vy > 0, ny >= 11, by < 11, abs(bx - px) <= 1.7 {
                let off = max(-1, min(1, (bx - px) / 1.7)), sp = speed
                vx = sp * 0.8 * off
                vy = -max(sp * 0.45, (sp * sp - vx * vx).squareRoot())
                ny = 10.99
            }
            by = ny
            if by >= 12 {
                lives -= 1
                if lives <= 0 { finish() } else { serve() }
                return
            }
            if bricks.allSatisfy({ !$0 }) { won = true; finish(); return }
        }
    }

    override func draw(_ s: inout Screen) {
        if isOver { if won { rainbowFill(&s) } else { redFlash(&s) }; return }
        s.clear(RGB(0, 0, 8))
        for i in 0..<bricks.count where bricks[i] { s.set(i % 12, i / 12 + 1, Self.rowColors[i / 12]) }
        for l in 0..<lives { s.set(l, 0, RGB(255, 255, 255)) }
        for dx in -1...1 { s.set(Int(px) + dx, 11, RGB(0, 200, 255)) }
        s.set(Int(floor(bx)), Int(floor(by)), RGB(255, 255, 255))
    }
}

// MARK: - Lights Out

final class LightsOut: Round {
    override var title: String { "Lights Out" }
    override var hint: String {
        "Turn off every light! Pressing a light flips it and its four neighbours (up, down, left, right). The puzzle is always solvable."
    }
    var on = [Bool](repeating: false, count: 16)
    var moves = 0
    override var score: Int? { moves }
    override var lowerIsBetter: Bool { true }
    override var scoreLabel: String { "Moves" }

    override func start() {
        repeat {
            on = [Bool](repeating: false, count: 16)
            for _ in 0..<(8 + Int.random(in: 0...4)) { flip(Int.random(in: 0..<16)) }
        } while on.allSatisfy({ !$0 })
    }

    func flip(_ i: Int) {
        let x = i % 4, y = i / 4
        for (nx, ny) in [(x, y), (x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where nx >= 0 && nx < 4 && ny >= 0 && ny < 4 {
            on[ny * 4 + nx].toggle()
        }
    }

    override func onPress(_ x: Int, _ y: Int) {
        guard !isOver, x % 3 < 2, y % 3 < 2, x / 3 < 4, y / 3 < 4 else { return }
        flip((y / 3) * 4 + x / 3); moves += 1
        if on.allSatisfy({ !$0 }) { finish() }
    }

    override func update(_ dt: Double) { super.update(dt); tickOver() }

    override func draw(_ s: inout Screen) {
        if isOver { rainbowFill(&s); return }
        s.clear()
        for i in 0..<16 {
            let cx = i % 4, cy = i / 4
            let c = on[i] ? hsv(Double(cx + cy) / 8 + t * 0.1) : RGB(6, 6, 22)
            for dy in 0..<2 { for dx in 0..<2 { s.set(cx * 3 + dx, cy * 3 + dy, c) } }
        }
    }
}
