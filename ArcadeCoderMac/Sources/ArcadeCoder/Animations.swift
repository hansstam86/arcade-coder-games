import SwiftUI
import ArcadeKit

/// Shared speed for the animation games.
final class AnimSettings: ObservableObject {
    @Published var speed = Prefs.double("anim.speed", 1.0) { didSet { Prefs.set(speed, "anim.speed") } }
}
let animSettings = AnimSettings()
let animationIDs: Set<String> = ["Plasma", "Kaleidoscope", "Lava Lamp", "Fireworks", "Galaxy"]

struct AnimControls: View {
    @ObservedObject var settings: AnimSettings
    var body: some View {
        HStack {
            Text("Speed").foregroundStyle(.secondary)
            Slider(value: $settings.speed, in: 0.2...3).frame(maxWidth: 220)
        }.padding(.horizontal)
    }
}

/// Base for the animations: a clock scaled by the speed slider.
class Anim: Game {
    var t = 0.0
    override func update(_ dt: Double) { t += min(dt, 0.2) * animSettings.speed }
    func hsv(_ h: Double, _ s: Double = 1, _ v: Double = 1) -> RGB { RainbowWave.hsv(h, s, max(0, min(1, v))) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let k = max(0, min(1, (x - a) / (b - a))); return k * k * (3 - 2 * k)
    }
}

// MARK: Plasma

final class Plasma: Anim {
    override var title: String { "Plasma" }
    override var hint: String { "Slow, swirling colour clouds. Press any pad to shake up the pattern." }
    override func onPress(_ x: Int, _ y: Int) { t += 1.5 }
    override func draw(_ s: inout Screen) {
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            let fx = Double(x), fy = Double(y)
            let cx = fx - 5.5 + 3 * sin(t * 0.5), cy = fy - 5.5 + 3 * cos(t * 0.4)
            let v = sin(fx * 0.5 + t) + sin(fy * 0.45 + t * 1.3) + sin((fx + fy) * 0.35 + t * 0.7)
                + sin((cx * cx + cy * cy).squareRoot() * 0.6 - t)
            s.set(x, y, hsv(v / 8 + t * 0.04))
        } }
    }
}

// MARK: Kaleidoscope

final class Kaleidoscope: Anim {
    override var title: String { "Kaleidoscope" }
    override var hint: String { "A mirrored, ever-changing pattern. Press any pad to change its shape." }
    var twist = 1.0
    override func onPress(_ x: Int, _ y: Int) { twist = twist == 1.0 ? 1.7 : (twist == 1.7 ? 0.6 : 1.0); t += 1 }
    override func draw(_ s: inout Screen) {
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            var u = abs(Double(x) - 5.5), w = abs(Double(y) - 5.5)
            if w > u { swap(&u, &w) }  // 8-way mirror
            let h = 0.5 * sin(u * 0.9 * twist - t) + 0.5 * cos(w * 1.2 * twist + t * 0.8) + t * 0.05
            let v = 0.65 + 0.35 * sin(u * w * 0.35 * twist + t * 1.5)
            s.set(x, y, hsv(h, 1, v))
        } }
    }
}

// MARK: Lava lamp

final class LavaLamp: Anim {
    override var title: String { "Lava Lamp" }
    override var hint: String { "Glowing blobs drift and merge. Press a pad to drop a new blob there." }
    struct Blob { var x, y, vx, vy, r: Double }
    var blobs: [Blob] = []
    override func start() {
        blobs = (0..<5).map { _ in Blob(x: .random(in: 2...9), y: .random(in: 2...9),
                                        vx: .random(in: -1...1) * 0.8, vy: .random(in: -1...1) * 0.8, r: .random(in: 1.6...2.6)) }
    }
    override func onPress(_ x: Int, _ y: Int) {
        blobs.append(Blob(x: Double(x), y: Double(y), vx: .random(in: -1...1), vy: .random(in: -1...1), r: 2.4))
        if blobs.count > 8 { blobs.removeFirst() }
    }
    override func update(_ dt: Double) {
        super.update(dt)
        let d = min(dt, 0.2) * animSettings.speed
        for i in blobs.indices {
            blobs[i].x += blobs[i].vx * d; blobs[i].y += blobs[i].vy * d
            if blobs[i].x < 0 || blobs[i].x > 11 { blobs[i].vx *= -1 }
            if blobs[i].y < 0 || blobs[i].y > 11 { blobs[i].vy *= -1 }
        }
    }
    override func draw(_ s: inout Screen) {
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            var f = 0.0
            for b in blobs { let dx = Double(x) - b.x, dy = Double(y) - b.y; f += b.r * b.r / (dx * dx + dy * dy + 0.6) }
            let k = Self.smooth(0.7, 1.6, f)
            // background: deep purple; blob: hot pink -> orange -> yellow as the field grows
            let bg = RGB(40, 0, 90)
            let hot = hsv(0.92 + 0.14 * min(1, f / 3.5), 1, 1)
            s.set(x, y, RGB(UInt8(Double(bg.r) * (1 - k) + Double(hot.r) * k),
                            UInt8(Double(bg.g) * (1 - k) + Double(hot.g) * k),
                            UInt8(Double(bg.b) * (1 - k) + Double(hot.b) * k)))
        } }
    }
}

// MARK: Fireworks

final class Fireworks: Anim {
    override var title: String { "Fireworks" }
    override var hint: String { "Fireworks burst over the board by themselves. Press a pad to launch one there." }
    struct Rocket { var x, y, target, hue: Double }
    struct Spark { var x, y, vx, vy, life, hue: Double }
    var rockets: [Rocket] = [], sparks: [Spark] = []
    var nextLaunch = 0.3

    func launch(x: Double, target: Double) {
        rockets.append(Rocket(x: x, y: 11, target: target, hue: .random(in: 0..<1)))
    }
    override func onPress(_ x: Int, _ y: Int) { launch(x: Double(x), target: Double(max(1, y))) }

    override func update(_ dt: Double) {
        let d = min(dt, 0.2) * animSettings.speed
        t += d; nextLaunch -= d
        if nextLaunch <= 0 { launch(x: .random(in: 2...9), target: .random(in: 2...6)); nextLaunch = .random(in: 0.6...1.6) }
        var burst: [Rocket] = []
        for i in rockets.indices { rockets[i].y -= 7 * d }
        rockets.removeAll { if $0.y <= $0.target { burst.append($0); return true }; return false }
        for r in burst {
            for k in 0..<20 {
                let a = Double(k) / 20 * 2 * .pi, sp = Double.random(in: 2.5...5)
                sparks.append(Spark(x: r.x, y: r.y, vx: cos(a) * sp, vy: sin(a) * sp, life: 1.3, hue: r.hue + .random(in: -0.04...0.04)))
            }
        }
        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * d; sparks[i].y += sparks[i].vy * d
            sparks[i].vy += 4 * d; sparks[i].vx *= 0.98
            sparks[i].life -= d
        }
        sparks.removeAll { $0.life <= 0 }
    }

    override func draw(_ s: inout Screen) {
        var buf = [Double](repeating: 0, count: Proto.n * 3)
        func add(_ x: Int, _ y: Int, _ c: RGB, _ k: Double) {
            guard x >= 0, x < Proto.w, y >= 0, y < Proto.h else { return }
            let i = (y * Proto.w + x) * 3
            buf[i] += Double(c.r) * k; buf[i + 1] += Double(c.g) * k; buf[i + 2] += Double(c.b) * k
        }
        for r in rockets { add(Int(r.x.rounded()), Int(r.y.rounded()), RGB(255, 230, 180), 1); add(Int(r.x.rounded()), Int(r.y.rounded()) + 1, RGB(255, 140, 40), 0.5) }
        for sp in sparks {
            let k = min(1, sp.life / 0.8), c = hsv(sp.hue, 0.9, 1)
            let px = Int(sp.x.rounded()), py = Int(sp.y.rounded())
            add(px, py, c, k)
            for (ox, oy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { add(px + ox, py + oy, c, k * 0.25) }
        }
        for i in 0..<Proto.n {
            s.px[i] = RGB(UInt8(min(255, buf[i * 3] + 2)), UInt8(min(255, buf[i * 3 + 1])), UInt8(min(255, buf[i * 3 + 2] + 6)))
        }
    }
}

// MARK: Galaxy

final class Galaxy: Anim {
    override var title: String { "Galaxy" }
    override var hint: String { "A slowly turning spiral galaxy with twinkling stars. Press any pad to change the number of arms." }
    var arms = 2.0
    let stars: [(Int, Int, Double)] = (0..<16).map { _ in (Int.random(in: 0..<12), Int.random(in: 0..<12), Double.random(in: 0..<6.28)) }
    override func onPress(_ x: Int, _ y: Int) { arms = arms >= 4 ? 2 : arms + 1 }
    override func draw(_ s: inout Screen) {
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            let fx = Double(x) - 5.5, fy = Double(y) - 5.5
            let r = (fx * fx + fy * fy).squareRoot(), a = atan2(fy, fx)
            let arm = 0.5 + 0.5 * cos(arms * (a - t * 0.4) + r * 0.9)
            let glow = pow(arm, 1.5) * Self.smooth(7.5, 1.5, r) + 0.9 * Self.smooth(2.4, 0.2, r)
            // core: white-gold, arms: magenta -> blue
            let hue = 0.75 - 0.18 * min(1, r / 6)
            let sat = 1 - Self.smooth(2.2, 0.0, r) * 0.85
            s.set(x, y, hsv(r < 1.6 ? 0.12 : hue, sat, 0.12 + min(1, glow)))
        } }
        for (sx, sy, ph) in stars {
            let tw = 0.5 + 0.5 * sin(t * 2.2 + ph)
            if tw > 0.55 { let cur = s.get(sx, sy); if Int(cur.r) + Int(cur.g) + Int(cur.b) < 300 { s.set(sx, sy, RGB(255, 255, 255)) } }
        }
    }
}
