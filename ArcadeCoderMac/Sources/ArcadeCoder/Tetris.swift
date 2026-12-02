import Foundation
import ArcadeKit

/// Tetris on 144 pads (ported from arcade.py): press the left third to move left,
/// the right third to move right, the middle to rotate.
final class Tetris: Game {
    override var title: String { "Tetris" }
    override var hint: String { "Press the left side of the board to move the piece left, the right side to move it right, and the middle to rotate it. Fill a whole row to clear it." }

    struct Piece { let cells: [(Int, Int)]; let color: RGB }
    static let pieces: [String: Piece] = [
        "I": Piece(cells: [(-1, 0), (0, 0), (1, 0), (2, 0)], color: RGB(0, 190, 190)),
        "O": Piece(cells: [(0, 0), (1, 0), (0, 1), (1, 1)], color: RGB(220, 200, 0)),
        "T": Piece(cells: [(-1, 0), (0, 0), (1, 0), (0, 1)], color: RGB(160, 0, 220)),
        "S": Piece(cells: [(0, 0), (1, 0), (-1, 1), (0, 1)], color: RGB(0, 200, 0)),
        "Z": Piece(cells: [(-1, 0), (0, 0), (0, 1), (1, 1)], color: RGB(220, 0, 0)),
        "J": Piece(cells: [(-1, 0), (0, 0), (1, 0), (1, 1)], color: RGB(0, 60, 230)),
        "L": Piece(cells: [(-1, 0), (0, 0), (1, 0), (-1, 1)], color: RGB(240, 90, 0)),
    ]

    var field = [[RGB?]](repeating: [RGB?](repeating: nil, count: Proto.w), count: Proto.h)
    var lines = 0
    var kind = "T"
    var cells: [(Int, Int)] = []
    var color = RGB.off
    var px = 5, py = 0
    var deadAt: Date?
    var nextFall = Date()

    var fallInterval: Double { max(0.25, 0.8 - Double(lines) * 0.03) }

    override func start() {
        nextFall = Date().addingTimeInterval(fallInterval)
        spawn()
    }

    func spawn() {
        kind = Self.pieces.keys.randomElement()!
        let p = Self.pieces[kind]!
        cells = p.cells; color = p.color; px = 5; py = 0
        if collides(cells, px, py) { deadAt = Date() }
    }

    func collides(_ cells: [(Int, Int)], _ px: Int, _ py: Int) -> Bool {
        cells.contains { dx, dy in
            let x = px + dx, y = py + dy
            return x < 0 || x >= Proto.w || y < 0 || y >= Proto.h || field[y][x] != nil
        }
    }

    override func onPress(_ x: Int, _ y: Int) {
        guard deadAt == nil else { return }
        if x < 4 {
            if !collides(cells, px - 1, py) { px -= 1 }
        } else if x >= 8 {
            if !collides(cells, px + 1, py) { px += 1 }
        } else if kind != "O" {
            let rot = cells.map { (-$0.1, $0.0) }
            for shift in [0, -1, 1, -2, 2] where !collides(rot, px + shift, py) {
                cells = rot; px += shift; break
            }
        }
    }

    func lock() {
        for (dx, dy) in cells { field[py + dy][px + dx] = color }
        let full = (0..<Proto.h).filter { y in field[y].allSatisfy { $0 != nil } }
        for y in full.reversed() { field.remove(at: y) }
        for _ in full { field.insert([RGB?](repeating: nil, count: Proto.w), at: 0) }
        lines += full.count
        spawn()
    }

    override func update(_ dt: Double) {
        if let t = deadAt {
            if Date().timeIntervalSince(t) > 3.5 { end() }
            return
        }
        let now = Date()
        while now >= nextFall && deadAt == nil {
            if collides(cells, px, py + 1) { lock() } else { py += 1 }
            nextFall = nextFall.addingTimeInterval(fallInterval)
        }
    }

    override func draw(_ s: inout Screen) {
        if deadAt != nil {  // game over: one green pad per cleared line
            s.clear()
            for i in 0..<min(lines, Proto.n) { s.px[i] = RGB(0, 160, 0) }
            return
        }
        s.clear(RGB(0, 0, 2))
        for y in 0..<Proto.h { for x in 0..<Proto.w { if let c = field[y][x] { s.set(x, y, c) } } }
        for (dx, dy) in cells { s.set(px + dx, py + dy, color) }
    }
}
