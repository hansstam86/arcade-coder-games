import SwiftUI
import ArcadeKit

/// Live settings for the Text game, edited in the UI.
final class MarqueeSettings: ObservableObject {
    @Published var text: String { didSet { UserDefaults.standard.set(text, forKey: "marqueeText") } }
    @Published var rainbow = Prefs.bool("text.rainbow", true) { didSet { Prefs.set(rainbow, "text.rainbow") } }
    @Published var color = Color(red: Prefs.double("text.r", 0), green: Prefs.double("text.g", 0.8), blue: Prefs.double("text.b", 1)) {
        didSet { let c = rgb; Prefs.set(Double(c.r) / 255, "text.r"); Prefs.set(Double(c.g) / 255, "text.g"); Prefs.set(Double(c.b) / 255, "text.b") }
    }
    @Published var speed = Prefs.double("text.speed", 7.0) { didSet { Prefs.set(speed, "text.speed") } }  // pixels per second
    init() { text = UserDefaults.standard.string(forKey: "marqueeText") ?? "HELLO ARCADE CODER  " }

    var rgb: RGB {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .cyan
        return RGB(UInt8(c.redComponent * 255), UInt8(c.greenComponent * 255), UInt8(c.blueComponent * 255))
    }
}

let marqueeSettings = MarqueeSettings()

/// Scrolling text in a 3x5 pixel font (ported from marquee.py).
final class Marquee: Game {
    override var title: String { "Text" }
    override var hint: String { "Type a message in the box below and it scrolls across the board." }
    private var columns: [[Bool]] = []
    private var shownText = "\u{0}"
    private var offset = -12.0
    private var lastTick = Date()

    static func render(_ text: String) -> [[Bool]] {
        var cols: [[Bool]] = []
        for ch in text.uppercased() {
            let glyph = pixelFont[ch] ?? unknownGlyph
            for c in 0..<glyph[0].count {
                cols.append((0..<5).map { Array(glyph[$0])[c] == "1" })
            }
            cols.append([Bool](repeating: false, count: 5))  // 1px spacing
        }
        return cols
    }

    override func update(_ dt: Double) {
        let s = marqueeSettings
        if s.text != shownText { shownText = s.text; columns = Self.render(s.text); offset = -12 }
        let now = Date(); let real = now.timeIntervalSince(lastTick); lastTick = now
        offset += s.speed * real
        if offset >= Double(max(1, columns.count) + 12) { offset = -12 }  // gap of one board width
    }

    override func draw(_ screen: inout Screen) {
        let s = marqueeSettings
        screen.clear(RGB(0, 0, 6))
        let base = Int(offset), solid = s.rgb, t = Date().timeIntervalSinceReferenceDate
        for sx in 0..<Proto.w {
            let ci = base + sx
            guard ci >= 0, ci < columns.count else { continue }
            let color: RGB
            if s.rainbow {
                let hue = (Double(ci) / 18.0 + t * 0.1).truncatingRemainder(dividingBy: 1)
                let c = NSColor(hue: hue, saturation: 1, brightness: 1, alpha: 1).usingColorSpace(.sRGB)!
                color = RGB(UInt8(c.redComponent * 255), UInt8(c.greenComponent * 255), UInt8(c.blueComponent * 255))
            } else { color = solid }
            for r in 0..<5 where columns[ci][r] { screen.set(sx, 3 + r, color) }
        }
    }
}
