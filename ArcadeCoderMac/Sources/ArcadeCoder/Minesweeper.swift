import Foundation
import ArcadeKit

final class Minesweeper: Game {
    override var title: String { "Minesweeper" }
    override var hint: String { "Press pads to uncover them. Coloured numbers say how many mines touch a pad (blue 1, green 2, yellow 3, orange 4). Avoid the 18 mines and uncover every other pad to win. In the window, right-click (or Control-click) a pad to flag a mine." }
    static let mineCount = 18
    static let numberColors: [RGB] = [
        .off, RGB(0, 0, 220), RGB(0, 200, 0), RGB(230, 200, 0), RGB(230, 90, 0),
        RGB(220, 0, 180), RGB(0, 200, 200), RGB(255, 255, 255), RGB(255, 40, 40),
    ]
    let covered = RGB(28, 28, 28)

    var mines = Set<Int>(), revealed = Set<Int>()
    var counts = [Int](repeating: 0, count: Proto.n)
    var placed = false, won = false, boom = false
    var flags = Set<Int>()
    override var score: Int? { revealed.count }
    override var scoreLabel: String { "Uncovered" }

    override func onSecondaryPress(_ x: Int, _ y: Int) {
        let idx = y * Proto.w + x
        guard !revealed.contains(idx) else { return }
        if flags.contains(idx) { flags.remove(idx) } else { flags.insert(idx) }
    }

    static func neighbors(_ i: Int) -> [Int] {
        let x = i % Proto.w, y = i / Proto.w
        var out: [Int] = []
        for dy in -1...1 { for dx in -1...1 where !(dx == 0 && dy == 0) {
            let nx = x + dx, ny = y + dy
            if nx >= 0, nx < Proto.w, ny >= 0, ny < Proto.h { out.append(ny * Proto.w + nx) }
        } }
        return out
    }

    func placeMines(safe: Int) {
        let forbidden = Set([safe] + Self.neighbors(safe))
        mines = Set((0..<Proto.n).filter { !forbidden.contains($0) }.shuffled().prefix(Self.mineCount))
        for i in 0..<Proto.n { counts[i] = Self.neighbors(i).filter { mines.contains($0) }.count }
        placed = true
    }

    override func onPress(_ x: Int, _ y: Int) {
        let idx = y * Proto.w + x
        guard !revealed.contains(idx), !flags.contains(idx) else { return }
        if !placed { placeMines(safe: idx) }
        if mines.contains(idx) { boom = true; end(won: false); return }
        var stack = [idx]
        while let cur = stack.popLast() {
            if revealed.contains(cur) || mines.contains(cur) { continue }
            revealed.insert(cur); flags.remove(cur)
            if counts[cur] == 0 { stack += Self.neighbors(cur).filter { !revealed.contains($0) } }
        }
        if revealed.count == Proto.n - Self.mineCount { won = true; end(won: true) }
    }

    override func draw(_ s: inout Screen) {
        for i in 0..<Proto.n {
            let c: RGB
            if won { c = RGB(0, 200, 0) }
            else if boom && mines.contains(i) { c = RGB(255, 0, 0) }
            else if revealed.contains(i) { c = Self.numberColors[counts[i]] }
            else if flags.contains(i) { c = sin(Date().timeIntervalSinceReferenceDate * 6) > 0 ? RGB(255, 0, 0) : RGB(110, 0, 0) }
            else { c = covered }
            s.px[i] = c
        }
    }
}

/// Tiny demo game: chase the green target.
final class Chase: Game {
    override var title: String { "Chase" }
    override var hint: String { "Press the green pad as fast as you can. Each hit moves it and adds a blue dot at the top." }
    var target = (5, 5), hits = 0
    override var score: Int? { hits }
    override func onPress(_ x: Int, _ y: Int) {
        if (x, y) == target {
            hits += 1
            target = (Int.random(in: 0..<Proto.w), Int.random(in: 0..<Proto.h))
        }
    }
    override func draw(_ s: inout Screen) {
        s.clear()
        for i in 0..<min(hits, Proto.w) { s.set(i, 0, RGB(0, 80, 220)) }
        s.set(target.0, target.1, RGB(0, 220, 0))
    }
}
