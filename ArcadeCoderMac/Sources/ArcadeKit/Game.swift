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

/// How a round ended. Games that end with an outcome get the shared end screen.
public enum Outcome: Equatable { case win, lose }

/// What the end screen is showing, for the Mac window's banner.
public struct EndInfo: Equatable {
    public let outcome: Outcome
    public let score: Int?
    public let scoreLabel: String
    public let newBest: Bool
    public let canRestart: Bool
}

open class Game {
    open var title: String { "Game" }
    /// One plain-English line telling the player how to play.
    open var hint: String { "" }
    /// Pause before restarting a game that ends without an outcome.
    open var restartDelay: Double { 2.5 }
    public internal(set) var finished = false
    public internal(set) var outcome: Outcome?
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
    /// Finish without a result; the loop restarts after `restartDelay`.
    public func end() { finished = true }
    /// Finish with a result; the loop plays the win or lose screen, then waits for a press.
    public func end(won: Bool) { outcome = won ? .win : .lose; finished = true }
}

/// Drives a Game: instantiate, tick, deliver presses, play the end screen, restart.
public final class GameLoop {
    public private(set) var screen = Screen()
    public private(set) var game: Game
    private let make: () -> Game
    private var last = Date()
    private var finishedAt: Date?
    private var frozen = Screen()
    private var newBest = false
    /// Called once when a game finishes. Return true if the result is a new best.
    public var onFinish: ((Game) -> Bool)?

    /// End screen timing: the game's own reveal, then the celebration, then the result.
    public static let reveal = 1.2, celebrate = 1.8, autoRestart = 15.0

    public init(_ make: @escaping () -> Game) {
        self.make = make
        game = make()
        game.start()
    }

    public func reset() { screen.clear(); restart() }

    private func restart() {
        game = make(); game.start(); last = Date(); finishedAt = nil; newBest = false
    }

    private var endElapsed: Double { finishedAt.map { Date().timeIntervalSince($0) } ?? 0 }

    public var endInfo: EndInfo? {
        guard game.finished, let o = game.outcome, finishedAt != nil else { return nil }
        // a losing score in a "fewer is better" game isn't worth showing
        let showScore = o == .win || !game.lowerIsBetter
        return EndInfo(outcome: o, score: showScore ? game.score : nil, scoreLabel: game.scoreLabel,
                       newBest: newBest, canRestart: endElapsed >= Self.reveal + Self.celebrate)
    }

    public func press(_ x: Int, _ y: Int) {
        if game.finished {
            if endInfo?.canRestart == true { restart() }  // "press any pad to play again"
            return
        }
        game.onPress(x, y)
        if game.finished { game.draw(&screen) }  // show the final frame
    }

    public func secondaryPress(_ x: Int, _ y: Int) {
        guard !game.finished else { return }
        game.onSecondaryPress(x, y)
    }

    public func key(_ k: GameKey) -> Bool {
        if game.finished {
            if k == .action, endInfo?.canRestart == true { restart(); return true }
            return false
        }
        let used = game.onKey(k)
        if game.finished { game.draw(&screen) }
        return used
    }

    @discardableResult
    public func tick() -> Screen {
        let now = Date()
        // cap dt so a stall or Mac sleep doesn't fast-forward the game
        let dt = min(now.timeIntervalSince(last), 0.25); last = now
        if game.finished {
            if finishedAt == nil { finishedAt = now; newBest = onFinish?(game) ?? false }
            let e = endElapsed
            guard let outcome = game.outcome else {
                if e >= game.restartDelay { restart() }
                return screen
            }
            if e < Self.reveal {  // let the game show how it ended (mines, a red snake…)
                game.update(dt); game.draw(&screen); frozen = screen
            } else if e < Self.reveal + Self.celebrate {
                EndScreen.celebrate(&screen, outcome, progress: (e - Self.reveal) / Self.celebrate, from: frozen)
            } else {
                if let info = endInfo { EndScreen.result(&screen, info, time: e) }
                if e > Self.autoRestart { restart() }
            }
            return screen
        }
        game.update(dt)
        game.draw(&screen)
        return screen
    }
}
