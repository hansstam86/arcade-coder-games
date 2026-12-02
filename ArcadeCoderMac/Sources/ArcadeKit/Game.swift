import Foundation

public struct RGB: Equatable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    public static let off = RGB(0, 0, 0)
}

/// 12x12 display-RGB framebuffer. (0,0) is top-left.
public struct Screen: Equatable {
    public var px = [RGB](repeating: .off, count: Proto.n)
    public init() {}
    public mutating func clear(_ c: RGB = .off) { px = [RGB](repeating: c, count: Proto.n) }
    public mutating func set(_ x: Int, _ y: Int, _ c: RGB) {
        if x >= 0, x < Proto.w, y >= 0, y < Proto.h { px[y * Proto.w + x] = c }
    }
    public func get(_ x: Int, _ y: Int) -> RGB { px[y * Proto.w + x] }
    /// The hardware swaps red and blue.
    public var deviceBytes: [UInt8] { px.flatMap { [$0.b, $0.g, $0.r] } }
}

/// Keys the Mac window forwards to games (arrows and space).
public enum GameKey { case up, down, left, right, action }

open class Game {
    open var title: String { "Game" }
    /// One plain-English line telling the player how to play.
    open var hint: String { "" }
    open var restartDelay: Double { 2.5 }
    public internal(set) var finished = false
    public init() {}
    open func start() {}
    open func onPress(_ x: Int, _ y: Int) {}
    /// Right-click / Control-click in the window (the board itself only has plain presses).
    open func onSecondaryPress(_ x: Int, _ y: Int) {}
    /// Keyboard input from the window. Return true if the game used the key.
    open func onKey(_ key: GameKey) -> Bool { false }
    /// Live score shown under the board, or nil for no score.
    open var score: Int? { nil }
    /// Score recorded as a best when the game finishes; nil means this round doesn't count.
    open var finalScore: Int? { score }
    open var lowerIsBetter: Bool { false }
    open var scoreLabel: String { "Score" }
    open func update(_ dt: Double) {}
    open func draw(_ screen: inout Screen) {}
    /// Finish the game; the loop restarts it after `restartDelay`.
    public func end() { finished = true }
}

/// Drives a Game: instantiate, tick, deliver presses, auto-restart.
public final class GameLoop {
    public private(set) var screen = Screen()
    public private(set) var game: Game
    private let make: () -> Game
    private var last = Date()
    private var finishedAt: Date?
    /// Called once each time a game finishes (before it restarts).
    public var onFinish: ((Game) -> Void)?

    public init(_ make: @escaping () -> Game) {
        self.make = make
        game = make()
        game.start()
    }

    public func reset() { screen.clear(); restart() }

    private func restart() {
        game = make(); game.start(); last = Date(); finishedAt = nil
    }

    public func press(_ x: Int, _ y: Int) {
        guard !game.finished else { return }
        game.onPress(x, y)
        if game.finished { game.draw(&screen) }  // show the final frame
    }

    public func secondaryPress(_ x: Int, _ y: Int) {
        guard !game.finished else { return }
        game.onSecondaryPress(x, y)
    }

    public func key(_ k: GameKey) -> Bool {
        guard !game.finished else { return false }
        let used = game.onKey(k)
        if game.finished { game.draw(&screen) }
        return used
    }

    @discardableResult
    public func tick() -> Screen {
        let now = Date()
        if game.finished {
            if let t = finishedAt {
                if now.timeIntervalSince(t) >= game.restartDelay { restart() }
            } else { finishedAt = now; onFinish?(game) }
            return screen
        }
        // cap dt so a stall or Mac sleep doesn't fast-forward the game
        let dt = min(now.timeIntervalSince(last), 0.25); last = now
        game.update(dt)
        game.draw(&screen)
        return screen
    }
}
