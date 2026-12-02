import SwiftUI
import AppKit
import ArcadeKit

struct GameEntry: Identifiable, Hashable {
    let id: String
    let icon: String  // SF Symbol
    let make: () -> Game
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Everything that moves without being a game, shown under the single "Animations" item.
let animationCatalog: [(group: String, entries: [GameEntry])] = [
    ("Quantum", [
        GameEntry(id: "Quantum Walk", icon: "atom") { QuantumWalk() },
        GameEntry(id: "Particle in a Box", icon: "waveform.path") { SchrodingerBox() },
        GameEntry(id: "Entangled Pairs", icon: "link") { EntangledPairs() },
    ]),
    ("Colour", [
        GameEntry(id: "Rainbow Wave", icon: "rainbow") { RainbowWave() },
        GameEntry(id: "Plasma", icon: "cloud") { Plasma() },
        GameEntry(id: "Kaleidoscope", icon: "circle.hexagongrid") { Kaleidoscope() },
        GameEntry(id: "Lava Lamp", icon: "drop") { LavaLamp() },
        GameEntry(id: "Fireworks", icon: "sparkle") { Fireworks() },
        GameEntry(id: "Galaxy", icon: "hurricane") { Galaxy() },
    ]),
]
let animationEntries = animationCatalog.flatMap { $0.entries }
let animationsID = "Animations"

/// All the games, shown under the single "Games" item.
/// (Chain Reaction is left out: its rules were hard to follow. ChainReaction.swift still works.)
let gameCatalog: [(group: String, entries: [GameEntry])] = [
    ("Puzzle & memory", [
        GameEntry(id: "Wordle", icon: "character.textbox") { Wordle() },
        GameEntry(id: "Minesweeper", icon: "burst") { Minesweeper() },
        GameEntry(id: "Simon", icon: "square.grid.2x2") { Simon() },
        GameEntry(id: "Colour Flood", icon: "paintbrush") { ColourFlood() },
        GameEntry(id: "Memory Match", icon: "rectangle.on.rectangle") { MemoryMatch() },
        GameEntry(id: "Lights Out", icon: "lightbulb") { LightsOut() },
    ]),
    ("Action", [
        GameEntry(id: "Tetris", icon: "square.stack.3d.up") { Tetris() },
        GameEntry(id: "Snake", icon: "scribble") { Snake() },
        GameEntry(id: "Breakout", icon: "rectangle.split.3x1") { Breakout() },
        GameEntry(id: "Whack-a-Mole", icon: "hammer") { WhackAMole() },
        GameEntry(id: "Chase", icon: "scope") { Chase() },
    ]),
]
let gameEntries = gameCatalog.flatMap { $0.entries }
let gamesID = "Games"

/// The sidebar. "Animations" and "Games" are single items holding a picker; their `make` is never used directly.
let catalog = [
    GameEntry(id: animationsID, icon: "sparkles") { animationEntries[0].make() },
    GameEntry(id: gamesID, icon: "gamecontroller") { gameEntries[0].make() },
    GameEntry(id: "Text", icon: "textformat") { Marquee() },
]

struct ScoreInfo: Equatable {
    let label: String, value: Int, best: Int?, newBest: Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var screen = Screen()
    @Published var hint = ""
    @Published var score: ScoreInfo?
    @Published var end: EndInfo?
    /// The last pad pressed (on the board or in the window) and how long ago, for the ripple.
    @Published var ripple: (x: Int, y: Int, age: Double)?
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
    var isGame: Bool { selected.id == gamesID }

    let link = BoardLink()
    private var loop: GameLoop
    private var timer: Timer?
    private var keyMonitor: Any?
    private var lut: [UInt8]
    private var newBestUntil = Date.distantPast
    private var pressedAt: (x: Int, y: Int, t: Date)?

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
        loop.onFinish = { [weak self] g in MainActor.assumeIsolated { self?.record(g) ?? false } }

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
        loop.onFinish = { [weak self] g in MainActor.assumeIsolated { self?.record(g) ?? false } }
        hint = loop.game.hint
        newBestUntil = .distantPast
        tick()
    }
    func reset() { loop.reset(); tick() }
    func press(x: Int, y: Int) { pressedAt = (x, y, Date()); loop.press(x, y); tick() }
    func secondaryPress(x: Int, y: Int) { pressedAt = (x, y, Date()); loop.secondaryPress(x, y); tick() }

    // MARK: best scores

    private var bestKey: String { "best.\(active.id)" }

    /// Saves a new best; returns true if this round set one.
    private func record(_ g: Game) -> Bool {
        guard let s = g.finalScore else { return false }
        let old = Prefs.int(bestKey)
        guard old == nil || (g.lowerIsBetter ? s < old! : s > old!) else { return false }
        Prefs.set(s, bestKey)
        newBestUntil = Date().addingTimeInterval(6)
        return true
    }

    private func updateStatus() {
        let g = loop.game
        let s = g.score.map { ScoreInfo(label: g.scoreLabel, value: $0, best: Prefs.int(bestKey), newBest: Date() < newBestUntil) }
        if s != score { score = s }
        let e = loop.endInfo
        if e != end { end = e }
        if let p = pressedAt {
            let age = Date().timeIntervalSince(p.t)
            if age > 0.4 { pressedAt = nil; ripple = nil } else { ripple = (p.x, p.y, age) }
        }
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
        updateStatus()
    }
}

// MARK: - Board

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

/// The virtual Arcade Coder: a dark bezel, unlit pads you can see, lit pads that glow.
struct BoardView: View {
    let screen: Screen
    let ripple: (x: Int, y: Int, age: Double)?
    let onPress: (Int, Int) -> Void
    let onSecondary: (Int, Int) -> Void
    @StateObject private var tracker = PressTracker()

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let inset = side * 0.05
            let cell = (side - 2 * inset) / CGFloat(Proto.w)
            let pad: (CGPoint) -> (Int, Int)? = { p in
                let x = Int(floor((p.x - inset) / cell)), y = Int(floor((p.y - inset) / cell))
                return x >= 0 && x < Proto.w && y >= 0 && y < Proto.h ? (x, y) : nil
            }
            Canvas { ctx, _ in
                func rect(_ x: Int, _ y: Int, _ grow: CGFloat = 0) -> CGRect {
                    CGRect(x: inset + CGFloat(x) * cell, y: inset + CGFloat(y) * cell, width: cell, height: cell)
                        .insetBy(dx: cell * 0.1 - grow, dy: cell * 0.1 - grow)
                }
                func color(_ c: RGB) -> Color { Color(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255) }
                // glow layer: a soft halo behind every lit pad
                ctx.drawLayer { layer in
                    layer.addFilter(.blur(radius: cell * 0.35))
                    for y in 0..<Proto.h { for x in 0..<Proto.w {
                        let c = screen.px[y * Proto.w + x]
                        if max(c.r, c.g, c.b) > 40 { layer.fill(Path(ellipseIn: rect(x, y, cell * 0.12)), with: .color(color(c).opacity(0.85))) }
                    } }
                }
                for y in 0..<Proto.h { for x in 0..<Proto.w {
                    let c = screen.px[y * Proto.w + x]
                    let lit = max(c.r, c.g, c.b) > 6
                    ctx.fill(Path(ellipseIn: rect(x, y)), with: .color(lit ? color(c) : Color(white: 0.11)))
                    if !lit { ctx.stroke(Path(ellipseIn: rect(x, y)), with: .color(Color(white: 0.2)), lineWidth: 0.5) }
                } }
                if let r = ripple {  // press feedback
                    let k = r.age / 0.4
                    ctx.stroke(Path(ellipseIn: rect(r.x, r.y, cell * 0.5 * k)),
                               with: .color(.white.opacity(0.9 * (1 - k))), lineWidth: 2)
                }
            }
            .frame(width: side, height: side)
            .background(
                RoundedRectangle(cornerRadius: side * 0.06)
                    .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: side * 0.06).strokeBorder(Color.white.opacity(0.08)))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            )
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

// MARK: - Pieces of the page

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: 460)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

struct Pill: View {
    let icon: String, text: String
    var tint: Color = .secondary
    var body: some View {
        Label(text, systemImage: icon)
            .font(.callout.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.15)))
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }
}

struct ScoreBar: View {
    let score: ScoreInfo
    var body: some View {
        HStack(spacing: 8) {
            Pill(icon: "number", text: "\(score.label) \(score.value)")
            if let b = score.best { Pill(icon: "trophy", text: "Best \(b)", tint: .orange) }
            if score.newBest { Pill(icon: "star.fill", text: "New best!", tint: .yellow) }
        }
    }
}

/// Shown under the board when a round ends, matching the board's end screen.
struct EndBanner: View {
    let end: EndInfo
    var body: some View {
        VStack(spacing: 6) {
            Text(end.outcome == .win ? "🎉  You win!" : "Game over")
                .font(.title2.bold())
                .foregroundStyle(end.outcome == .win ? Color.green : Color.red)
            if let s = end.score {
                Text("\(end.scoreLabel): \(s)" + (end.newBest ? "   🏆 New best!" : ""))
                    .font(.headline.monospacedDigit())
            }
            Text(end.canRestart ? "Press any pad, click the board or hit Space to play again" : " ")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(.vertical, 12).padding(.horizontal, 20)
        .background(RoundedRectangle(cornerRadius: 14).fill((end.outcome == .win ? Color.green : Color.red).opacity(0.12)))
    }
}

struct GroupPicker: View {
    let groups: [(group: String, entries: [GameEntry])]
    @Binding var selection: GameEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(groups, id: \.group) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.group.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 6)], spacing: 6) {
                        ForEach(group.entries) { e in
                            let on = selection == e
                            Button { selection = e } label: {
                                Label(e.id, systemImage: e.icon)
                                    .font(.callout.weight(on ? .semibold : .regular))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.08)))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 1.5))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }
}

struct TextControls: View {
    @ObservedObject var settings: MarqueeSettings
    var body: some View {
        VStack(spacing: 10) {
            TextField("Type a message for the board…", text: $settings.text)
                .textFieldStyle(.roundedBorder).font(.title3)
            HStack {
                Toggle("Rainbow", isOn: $settings.rainbow)
                ColorPicker("Colour", selection: $settings.color).disabled(settings.rainbow)
                Spacer()
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: $settings.speed, in: 2...20).frame(maxWidth: 140)
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var link: BoardLink

    var hasControls: Bool {
        let id = model.active.id
        return quantumIDs.contains(id) || animationIDs.contains(id) || ["Rainbow Wave", "Text", "Wordle"].contains(id)
    }

    var body: some View {
        NavigationSplitView {
            List(catalog, selection: $model.selected) { e in Label(e.id, systemImage: e.icon).tag(e) }
                .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        // header: what's running
                        HStack(spacing: 10) {
                            Image(systemName: model.active.icon).font(.title2).foregroundStyle(Color.accentColor)
                            Text(model.active.id).font(.title2.bold())
                            Spacer()
                        }
                        .frame(maxWidth: 560).padding(.horizontal).padding(.top, 14)

                        if model.selected.id == animationsID { GroupPicker(groups: animationCatalog, selection: $model.animation) }
                        if model.selected.id == gamesID { GroupPicker(groups: gameCatalog, selection: $model.game) }

                        BoardView(screen: model.screen, ripple: model.ripple, onPress: model.press, onSecondary: model.secondaryPress)
                            .frame(height: 340)

                        if let end = model.end { EndBanner(end: end) }
                        else if let s = model.score { ScoreBar(score: s) }

                        if !model.hint.isEmpty {
                            Card {
                                Label(model.hint, systemImage: "info.circle")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if hasControls {
                            Card {
                                VStack(spacing: 10) {
                                    if quantumIDs.contains(model.active.id) { QuantumControls(id: model.active.id, settings: quantumSettings) }
                                    if animationIDs.contains(model.active.id) { AnimControls(settings: animSettings) }
                                    if model.active.id == "Rainbow Wave" { WaveControls(settings: waveSettings) }
                                    if model.active.id == "Text" { TextControls(settings: marqueeSettings) }
                                    if model.active.id == "Wordle" { WordleControls(st: wordleState) }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.bottom, 16)
                }
                Divider()
                StatusBar(model: model, link: link)
            }
        }
        .frame(minWidth: 640, minHeight: 460)
        .onAppear { link.connect() }
    }
}

struct StatusBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var link: BoardLink

    var tint: Color {
        switch link.state {
        case .ready: .green
        case .scanning, .connecting, .preparing: .orange
        default: .red
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Label(link.detail, systemImage: link.state == .ready ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                .font(.callout).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(tint)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(tint.opacity(0.12)))
            Spacer(minLength: 8)
            Image(systemName: "sun.min").foregroundStyle(.secondary)
            Slider(value: $model.brightness, in: 0.3...1.8).frame(width: 90).help("Board brightness")
            Image(systemName: "sun.max").foregroundStyle(.secondary)
            Button { model.reset() } label: { Label("Restart", systemImage: "arrow.counterclockwise") }
                .help("Restart the current game or animation")
            if link.state == .idle || link.state == .bluetoothOff || link.state == .unauthorized {
                Button { link.connect() } label: { Label("Connect", systemImage: "link") }
                    .buttonStyle(.borderedProminent).keyboardShortcut("b")
            } else {
                Button { link.disconnect() } label: { Label("Disconnect", systemImage: "xmark.circle") }
            }
        }
        .padding(10)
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
            .defaultSize(width: 780, height: 720)
    }
}
