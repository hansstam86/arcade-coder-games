import SwiftUI
import ArcadeKit

enum WaveStyle: String, CaseIterable, Identifiable {
    case diagonal = "Diagonal", horizontal = "Sideways", rings = "Rings", swirl = "Swirl"
    var id: String { rawValue }
}

/// Live settings for the Rainbow Wave, edited in the UI.
final class WaveSettings: ObservableObject {
    @Published var style = Prefs.raw("wave.style", WaveStyle.swirl) { didSet { Prefs.set(style.rawValue, "wave.style") } }
    @Published var speed = Prefs.double("wave.speed", 0.15) { didSet { Prefs.set(speed, "wave.speed") } }  // colour cycles per second
    @Published var size = Prefs.double("wave.size", 12.0) { didSet { Prefs.set(size, "wave.size") } }     // wavelength in pads
}

let waveSettings = WaveSettings()

/// A flowing rainbow. Press any pad to send a white ripple across the board.
final class RainbowWave: Game {
    override var title: String { "Rainbow Wave" }
    override var hint: String { "A flowing rainbow. Press any pad to send a ripple across the board. Pick a style and adjust the speed and size below." }

    private var phase = 0.0
    private var last = Date()
    private var ripples: [(x: Double, y: Double, t: Date)] = []

    static func hsv(_ h: Double, _ s: Double, _ v: Double) -> RGB {
        let hh = (h - floor(h)) * 6, i = Int(hh), f = hh - Double(i)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let (r, g, b): (Double, Double, Double)
        switch i % 6 {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }
        return RGB(UInt8(r * 255), UInt8(g * 255), UInt8(b * 255))
    }

    override func onPress(_ x: Int, _ y: Int) {
        ripples.append((Double(x), Double(y), Date()))
        if ripples.count > 6 { ripples.removeFirst() }
    }

    override func update(_ dt: Double) {
        let now = Date()
        phase += waveSettings.speed * now.timeIntervalSince(last)
        last = now
        ripples.removeAll { now.timeIntervalSince($0.t) > 2.0 }
    }

    override func draw(_ s: inout Screen) {
        let cfg = waveSettings, now = Date()
        let size = max(2, cfg.size)
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            let fx = Double(x) - 5.5, fy = Double(y) - 5.5
            let d: Double
            switch cfg.style {
            case .diagonal: d = (Double(x) + Double(y)) / size
            case .horizontal: d = Double(x) / size
            case .rings: d = (fx * fx + fy * fy).squareRoot() / size
            case .swirl: d = atan2(fy, fx) / (2 * .pi) + (fx * fx + fy * fy).squareRoot() / size
            }
            var c = Self.hsv(phase - d, 1, 1)
            // ripples: a bright ring expanding from the pressed pad
            for r in ripples {
                let age = now.timeIntervalSince(r.t)
                let dist = ((Double(x) - r.x) * (Double(x) - r.x) + (Double(y) - r.y) * (Double(y) - r.y)).squareRoot()
                let k = max(0, 1 - abs(dist - age * 7) / 1.4) * max(0, 1 - age / 2.0)
                if k > 0 {
                    c = RGB(UInt8(Double(c.r) + (255 - Double(c.r)) * k),
                            UInt8(Double(c.g) + (255 - Double(c.g)) * k),
                            UInt8(Double(c.b) + (255 - Double(c.b)) * k))
                }
            }
            s.set(x, y, c)
        } }
    }
}

struct WaveControls: View {
    @ObservedObject var settings: WaveSettings
    var body: some View {
        VStack(spacing: 8) {
            Picker("Style", selection: $settings.style) {
                ForEach(WaveStyle.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).frame(maxWidth: 340)
            HStack {
                Text("Speed").foregroundStyle(.secondary)
                Slider(value: $settings.speed, in: 0.02...0.6).frame(maxWidth: 140)
                Text("Size").foregroundStyle(.secondary)
                Slider(value: $settings.size, in: 4...30).frame(maxWidth: 140)
            }
        }.padding(.horizontal)
    }
}
