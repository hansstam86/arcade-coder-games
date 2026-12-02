import SwiftUI
import AppKit
import ArcadeKit

struct GameEntry: Identifiable, Hashable {
    let id: String
    let make: () -> Game
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Everything that moves without being a game, shown under the single "Animations" item.
let animationCatalog: [(group: String, entries: [GameEntry])] = [
    ("Quantum", [
        GameEntry(id: "Quantum Walk") { QuantumWalk() },
        GameEntry(id: "Particle in a Box") { SchrodingerBox() },
        GameEntry(id: "Entangled Pairs") { EntangledPairs() },
    ]),
    ("Colour", [
        GameEntry(id: "Rainbow Wave") { RainbowWave() },
        GameEntry(id: "Plasma") { Plasma() },
        GameEntry(id: "Kaleidoscope") { Kaleidoscope() },
        GameEntry(id: "Lava Lamp") { LavaLamp() },
        GameEntry(id: "Fireworks") { Fireworks() },
        GameEntry(id: "Galaxy") { Galaxy() },
    ]),
]
let animationEntries = animationCatalog.flatMap { $0.entries }
let animationsID = "Animations"

/// All the games, shown under the single "Games" item.
/// (Chain Reaction is left out: its rules were hard to follow. ChainReaction.swift still works.)
let gameCatalog: [(group: String, entries: [GameEntry])] = [
    ("Puzzle & memory", [
        GameEntry(id: "Wordle") { Wordle() },
        GameEntry(id: "Minesweeper") { Minesweeper() },
        GameEntry(id: "Simon") { Simon() },
        GameEntry(id: "Colour Flood") { ColourFlood() },
        GameEntry(id: "Memory Match") { MemoryMatch() },
        GameEntry(id: "Lights Out") { LightsOut() },
    ]),
    ("Action", [
        GameEntry(id: "Tetris") { Tetris() },
        GameEntry(id: "Snake") { Snake() },
        GameEntry(id: "Breakout") { Breakout() },
        GameEntry(id: "Whack-a-Mole") { WhackAMole() },
        GameEntry(id: "Chase") { Chase() },
    ]),
]
let gameEntries = gameCatalog.flatMap { $0.entries }
let gamesID = "Games"

/// The sidebar. "Animations" and "Games" are single items holding a picker; their `make` is never used directly.
let catalog = [
    GameEntry(id: animationsID) { animationEntries[0].make() },
    GameEntry(id: gamesID) { gameEntries[0].make() },
    GameEntry(id: "Text") { Marquee() },
]

@MainActor
final class AppModel: ObservableObject {
    @Published var screen = Screen()
    @Published var hint = ""
    @Published var scoreText = ""
    @Published var selected: GameEntry { didSet { Prefs.set(selected.id, "sel.item"); load(active) } }
    @Published var animation: GameEntry {
        didSet { Prefs.set(animation.id, "sel.animation"); if selected.id == animationsID { load(active) } }
    }
    @Published var game: GameEntry {
        didSet { Prefs.set(game.id, "sel.game"); if selected.id == gamesID { load(active) } }
    }
    /// Board brightness. Below 1 dims everything; above 1 lifts dim colours (LEDs look darker than their value).
    @Published var brightness = Prefs.double("brightness", 1.2) {
        didSet { Prefs.set(brightness, "brightness"); lut = Self.makeLUT(brightness) }
    }

    /// What is actually running: the chosen animation or game, or the selected item itself.
    var active: GameEntry {
        switch selected.id {
        case animationsID: animation
        case gamesID: game
        default: selected
        }
    }
    let link = BoardLink()
    private var loop: GameLoop
    private var timer: Timer?
    private var keyMonitor: Any?
    private var lut: [UInt8]
    private var newBestUntil = Date.distantPast

    init() {
        func find(_ list: [GameEntry], _ key: String) -> GameEntry {
            Prefs.string(key).flatMap { id in list.first { $0.id == id } } ?? list[0]
        }
        let sel = find(catalog, "sel.item"), anim = find(animationEntries, "sel.animation"), gm = find(gameEntries, "sel.game")
        selected = sel; animation = anim; game = gm
        let start = sel.id == animationsID ? anim : (sel.id == gamesID ? gm : sel)
        loop = GameLoop(start.make)
        lut = Self.makeLUT(Prefs.double("brightness", 1.2))
        hint = loop.game.hint
        loop.onFinish = { [weak self] g in MainActor.assumeIsolated { self?.record(g) } }

        link.onPress = { [weak self] idx in
            MainActor.assumeIsolated { self?.press(x: idx % Proto.w, y: idx / Proto.w) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // arrow keys and space go to the game, unless you're typing in a text field
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            let code = ev.keyCode, mods = ev.modifierFlags
            let used = MainActor.assumeIsolated { self?.handleKey(code: code, mods: mods) ?? false }
            return used ? nil : ev
        }
    }

    private func handleKey(code: UInt16, mods: NSEvent.ModifierFlags) -> Bool {
        if NSApp.keyWindow?.firstResponder is NSTextView { return false }
        if !mods.intersection([.command, .control, .option]).isEmpty { return false }
        let key: GameKey
        switch code {
        case 123: key = .left
        case 124: key = .right
        case 125: key = .down
        case 126: key = .up
        case 49: key = .action
        default: return false
        }
        guard loop.key(key) else { return false }
        tick()
        return true
    }

    private func load(_ e: GameEntry) {
        loop = GameLoop(e.make)
        loop.onFinish = { [weak self] g in MainActor.assumeIsolated { self?.record(g) } }
        hint = loop.game.hint
        newBestUntil = .distantPast
        tick()
    }
    func reset() { loop.reset(); tick() }
    func press(x: Int, y: Int) { loop.press(x, y); tick() }
    func secondaryPress(x: Int, y: Int) { loop.secondaryPress(x, y); tick() }

    // MARK: best scores

    private var bestKey: String { "best.\(active.id)" }

    private func record(_ g: Game) {
        guard let s = g.finalScore else { return }
        let old = Prefs.int(bestKey)
        if old == nil || (g.lowerIsBetter ? s < old! : s > old!) {
            Prefs.set(s, bestKey)
            newBestUntil = Date().addingTimeInterval(4)
        }
    }

    private func updateScoreText() {
        let g = loop.game
        var text = ""
        if let s = g.score {
            text = "\(g.scoreLabel): \(s)"
            if let b = Prefs.int(bestKey) { text += "   ·   Best: \(b)" }
            if Date() < newBestUntil { text += "   🏆 New best!" }
        }
        if text != scoreText { scoreText = text }
    }

    // MARK: frames

    static func makeLUT(_ b: Double) -> [UInt8] {
        (0..<256).map { v in
            let f = Double(v) / 255
            let out = b <= 1 ? f * b : pow(f, 1 / b)
            return UInt8(max(0, min(255, (out * 255).rounded())))
        }
    }

    private func tick() {
        var s = loop.tick()
        for i in 0..<Proto.n {
            let c = s.px[i]
            s.px[i] = RGB(lut[Int(c.r)], lut[Int(c.g)], lut[Int(c.b)])
        }
        if s != screen { screen = s }
        link.send(s.deviceBytes)
        updateScoreText()
    }
}

/// Catches right-clicks over the board; lets every other mouse event fall through to SwiftUI.
struct RightClickCatcher: NSViewRepresentable {
    let onRightClick: (CGPoint) -> Void
    func makeNSView(context: Context) -> CatcherView { let v = CatcherView(); v.onRightClick = onRightClick; return v }
    func updateNSView(_ v: CatcherView, context: Context) { v.onRightClick = onRightClick }

    final class CatcherView: NSView {
        var onRightClick: ((CGPoint) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let t = NSApp.currentEvent?.type, t == .rightMouseDown || t == .rightMouseUp else { return nil }
            return super.hitTest(point)
        }
        override func rightMouseDown(with e: NSEvent) { onRightClick?(convert(e.locationInWindow, from: nil)) }
    }
}

/// Remembers whether the mouse is down, so one click is one press.
/// (A class instead of @State: @State needs a macro plugin the Command Line Tools don't ship.)
final class PressTracker: ObservableObject { var isDown = false }

struct BoardView: View {
    let screen: Screen
    let onPress: (Int, Int) -> Void
    let onSecondary: (Int, Int) -> Void
    @StateObject private var tracker = PressTracker()

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cell = side / CGFloat(Proto.w)
            let pad: (CGPoint) -> (Int, Int)? = { p in
                let x = Int(p.x / cell), y = Int(p.y / cell)
                return x >= 0 && x < Proto.w && y >= 0 && y < Proto.h ? (x, y) : nil
            }
            Canvas { ctx, _ in
                for y in 0..<Proto.h { for x in 0..<Proto.w {
                    let c = screen.px[y * Proto.w + x]
                    let r = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell).insetBy(dx: cell * 0.08, dy: cell * 0.08)
                    ctx.fill(Path(ellipseIn: r), with: .color(Color(red: Double(c.r)/255, green: Double(c.g)/255, blue: Double(c.b)/255)))
                } }
            }
            .frame(width: side, height: side)
            .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 14))
            // press on mouse-down (not release) so fast games feel responsive
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard !tracker.isDown else { return }
                    tracker.isDown = true
                    guard let (x, y) = pad(v.startLocation) else { return }
                    if NSEvent.modifierFlags.contains(.control) { onSecondary(x, y) } else { onPress(x, y) }
                }
                .onEnded { _ in tracker.isDown = false })
            .overlay(RightClickCatcher { p in if let (x, y) = pad(p) { onSecondary(x, y) } })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct TextControls: View {
    @ObservedObject var settings: MarqueeSettings
    var body: some View {
        VStack(spacing: 8) {
            TextField("Type a message for the board…", text: $settings.text)
                .textFieldStyle(.roundedBorder).font(.title3)
            HStack {
                Toggle("Rainbow", isOn: $settings.rainbow)
                ColorPicker("Colour", selection: $settings.color).disabled(settings.rainbow)
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: $settings.speed, in: 2...20).frame(maxWidth: 160)
            }
        }.padding(.horizontal)
    }
}

struct GroupPicker: View {
    let groups: [(group: String, entries: [GameEntry])]
    @Binding var selection: GameEntry
    var body: some View {
        VStack(spacing: 8) {
            ForEach(groups, id: \.group) { group in
                VStack(spacing: 4) {
                    Text(group.group.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], spacing: 6) {
                        ForEach(group.entries) { e in
                            Button(e.id) { selection = e }
                                .buttonStyle(.bordered).controlSize(.small)
                                .tint(selection == e ? .accentColor : nil)
                                .fontWeight(selection == e ? .bold : .regular)
                        }
                    }
                }
            }
        }.padding(.top, 10).padding(.horizontal).frame(maxWidth: 480)
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var link: BoardLink
    var body: some View {
        NavigationSplitView {
            List(catalog, selection: $model.selected) { Text($0.id).tag($0) }
                .navigationSplitViewColumnWidth(min: 150, ideal: 170)
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        if model.selected.id == animationsID { GroupPicker(groups: animationCatalog, selection: $model.animation) }
                        if model.selected.id == gamesID { GroupPicker(groups: gameCatalog, selection: $model.game) }
                        BoardView(screen: model.screen, onPress: model.press, onSecondary: model.secondaryPress)
                            .frame(height: 340).padding(.top)
                        if !model.scoreText.isEmpty {
                            Text(model.scoreText).font(.headline.monospacedDigit())
                        }
                        if !model.hint.isEmpty {
                            Text(model.hint).font(.callout).multilineTextAlignment(.center)
                                .frame(maxWidth: 440).padding(.horizontal)
                        }
                        if quantumIDs.contains(model.active.id) { QuantumControls(id: model.active.id, settings: quantumSettings) }
                        if animationIDs.contains(model.active.id) { AnimControls(settings: animSettings) }
                        if model.active.id == "Rainbow Wave" { WaveControls(settings: waveSettings) }
                        if model.active.id == "Text" { TextControls(settings: marqueeSettings) }
                        if model.active.id == "Wordle" { WordleControls(st: wordleState) }
                    }.frame(maxWidth: .infinity).padding(.bottom, 12)
                }
                Divider()
                HStack(spacing: 10) {
                    Circle().fill(color).frame(width: 10, height: 10)
                    Text(link.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    Image(systemName: "sun.min").foregroundStyle(.secondary)
                    Slider(value: $model.brightness, in: 0.3...1.8).frame(width: 90).help("Board brightness")
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                    Button("Restart") { model.reset() }
                    if link.state == .idle || link.state == .bluetoothOff || link.state == .unauthorized {
                        Button("Connect board") { link.connect() }.keyboardShortcut("b")
                    } else { Button("Disconnect") { link.disconnect() } }
                }.padding(10)
            }
        }
        .frame(minWidth: 600, minHeight: 440)
        .onAppear { link.connect() }
    }
    var color: Color {
        switch link.state {
        case .ready: .green
        case .scanning, .connecting, .preparing: .yellow
        default: .red
        }
    }
}

/// Quit when the window closes, so the app lets go of the board (otherwise ArcadeOS can't connect).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ArcadeCoderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup("Arcade Coder") { ContentView(model: model, link: model.link) }
            .defaultSize(width: 720, height: 600)
    }
}
