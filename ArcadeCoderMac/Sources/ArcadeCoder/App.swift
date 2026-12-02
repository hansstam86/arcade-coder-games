import SwiftUI
import ArcadeKit

struct GameEntry: Identifiable, Hashable {
    let id: String
    let make: () -> Game
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

let catalog = [
    GameEntry(id: "Quantum Walk") { QuantumWalk() },
    GameEntry(id: "Particle in a Box") { SchrodingerBox() },
    GameEntry(id: "Entangled Pairs") { EntangledPairs() },
    GameEntry(id: "Rainbow Wave") { RainbowWave() },
    GameEntry(id: "Plasma") { Plasma() },
    GameEntry(id: "Kaleidoscope") { Kaleidoscope() },
    GameEntry(id: "Lava Lamp") { LavaLamp() },
    GameEntry(id: "Fireworks") { Fireworks() },
    GameEntry(id: "Galaxy") { Galaxy() },
    GameEntry(id: "Simon") { Simon() },
    GameEntry(id: "Text") { Marquee() },
    GameEntry(id: "Wordle") { Wordle() },
    GameEntry(id: "Minesweeper") { Minesweeper() },
    GameEntry(id: "Chain Reaction") { ChainReaction() },
    GameEntry(id: "Tetris") { Tetris() },
    GameEntry(id: "Chase") { Chase() },
]

@MainActor
final class AppModel: ObservableObject {
    @Published var screen = Screen()
    @Published var hint = ""
    @Published var selected = catalog[0] { didSet { load(selected) } }
    let link = BoardLink()
    private var loop: GameLoop
    private var timer: Timer?

    init() {
        loop = GameLoop(catalog[0].make)
        hint = loop.game.hint
        link.onPress = { [weak self] idx in
            MainActor.assumeIsolated { self?.loop.press(idx % Proto.w, idx / Proto.w) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func load(_ e: GameEntry) { loop = GameLoop(e.make); hint = loop.game.hint; tick() }
    func reset() { loop.reset(); tick() }
    func press(x: Int, y: Int) { loop.press(x, y); tick() }

    private func tick() {
        let s = loop.tick()
        if s != screen { screen = s }
        link.send(s.deviceBytes)
    }
}

struct BoardView: View {
    let screen: Screen
    let onPress: (Int, Int) -> Void
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cell = side / CGFloat(Proto.w)
            Canvas { ctx, _ in
                for y in 0..<Proto.h { for x in 0..<Proto.w {
                    let c = screen.px[y * Proto.w + x]
                    let r = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell).insetBy(dx: cell * 0.08, dy: cell * 0.08)
                    ctx.fill(Path(ellipseIn: r), with: .color(Color(red: Double(c.r)/255, green: Double(c.g)/255, blue: Double(c.b)/255)))
                } }
            }
            .frame(width: side, height: side)
            .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 14))
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                let x = Int(v.location.x / cell), y = Int(v.location.y / cell)
                if x >= 0, x < Proto.w, y >= 0, y < Proto.h { onPress(x, y) }
            })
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
                        BoardView(screen: model.screen, onPress: model.press)
                            .frame(height: 340).padding(.top)
                        if !model.hint.isEmpty {
                            Text(model.hint).font(.callout).multilineTextAlignment(.center)
                                .frame(maxWidth: 440).padding(.horizontal)
                        }
                        if quantumIDs.contains(model.selected.id) { QuantumControls(id: model.selected.id, settings: quantumSettings) }
                        if animationIDs.contains(model.selected.id) { AnimControls(settings: animSettings) }
                        if model.selected.id == "Rainbow Wave" { WaveControls(settings: waveSettings) }
                        if model.selected.id == "Text" { TextControls(settings: marqueeSettings) }
                        if model.selected.id == "Wordle" { WordleControls(st: wordleState) }
                    }.frame(maxWidth: .infinity).padding(.bottom, 12)
                }
                Divider()
                HStack {
                    Circle().fill(color).frame(width: 10, height: 10)
                    Text(link.detail).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset game") { model.reset() }
                    if link.state == .idle || link.state == .bluetoothOff || link.state == .unauthorized {
                        Button("Connect board") { link.connect() }.keyboardShortcut("b")
                    } else { Button("Disconnect") { link.disconnect() } }
                }.padding(10)
            }
        }
        .frame(minWidth: 560, minHeight: 440)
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

@main
struct ArcadeCoderApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup("Arcade Coder") { ContentView(model: model, link: model.link) }
            .defaultSize(width: 720, height: 600)
    }
}
