import SwiftUI
import ArcadeKit

enum WalkMode: String, CaseIterable, Identifiable {
    case look = "Look (measure)", drop = "Drop particle"
    var id: String { rawValue }
}
enum PotentialKind: String, CaseIterable, Identifiable {
    case box = "Empty box", slit = "Double slit", barrier = "Tunnel barrier", bowl = "Bowl"
    var id: String { rawValue }
}

final class QuantumSettings: ObservableObject {
    @Published var walkMode = Prefs.raw("q.walkMode", WalkMode.look) { didSet { Prefs.set(walkMode.rawValue, "q.walkMode") } }
    @Published var potential = Prefs.raw("q.potential", PotentialKind.slit) { didSet { Prefs.set(potential.rawValue, "q.potential") } }
}
let quantumSettings = QuantumSettings()
let quantumIDs: Set<String> = ["Quantum Walk", "Particle in a Box"]

struct QuantumControls: View {
    let id: String
    @ObservedObject var settings: QuantumSettings
    var body: some View {
        VStack(spacing: 8) {
            if id == "Quantum Walk" {
                Picker("Press does", selection: $settings.walkMode) {
                    ForEach(WalkMode.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 340)
            } else {
                Picker("Setup", selection: $settings.potential) {
                    ForEach(PotentialKind.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 440)
            }
            AnimControls(settings: animSettings)
        }
    }
}

// MARK: - Quantum walk

/// A 2D discrete-time quantum walk (Grover coin) on the 12x12 board.
/// Brightness = probability of finding the particle at a pad, colour = quantum phase.
/// "Look" mode asks "is it here?": a yes collapses the particle onto the pad,
/// a no removes the pad from the wave, which reshapes everything else.
final class QuantumWalk: Anim {
    override var title: String { "Quantum Walk" }
    override var hint: String {
        "A quantum particle spreading out. Brightness = where it's likely to be, colour = its quantum phase. In Look mode, press a pad to ask \"is it here?\": if yes it collapses there, if no the wave reshapes around the hole. Drop mode puts the particle where you press."
    }
    static let dx = [0, 1, 0, -1], dy = [-1, 0, 1, 0]  // up, right, down, left
    var re = [Double](repeating: 0, count: Proto.n * 4)
    var im = [Double](repeating: 0, count: Proto.n * 4)
    var stepClock = 0.0
    var flashes: [(idx: Int, hit: Bool, t: Date)] = []

    override func start() { drop(at: 5 * Proto.w + 5) }

    func drop(at site: Int) {
        for i in 0..<re.count { re[i] = 0; im[i] = 0 }
        let a = 0.5
        re[site * 4 + 0] = a; im[site * 4 + 1] = a; im[site * 4 + 2] = -a; re[site * 4 + 3] = -a
    }

    func prob(_ site: Int) -> Double {
        (0..<4).reduce(0) { $0 + re[site * 4 + $1] * re[site * 4 + $1] + im[site * 4 + $1] * im[site * 4 + $1] }
    }

    override func onPress(_ x: Int, _ y: Int) {
        let site = y * Proto.w + x
        switch quantumSettings.walkMode {
        case .drop:
            drop(at: site); flashes.append((site, true, Date()))
        case .look:
            let p = prob(site)
            if Double.random(in: 0..<1) < p {  // found it: collapse onto this pad
                for s in 0..<Proto.n where s != site { for d in 0..<4 { re[s * 4 + d] = 0; im[s * 4 + d] = 0 } }
                renormalize()
                flashes.append((site, true, Date()))
            } else {  // not here: remove this pad from the wave
                for d in 0..<4 { re[site * 4 + d] = 0; im[site * 4 + d] = 0 }
                renormalize()
                flashes.append((site, false, Date()))
            }
        }
        if flashes.count > 8 { flashes.removeFirst() }
    }

    func renormalize() {
        let tot = (0..<Proto.n).reduce(0) { $0 + prob($1) }
        guard tot > 1e-12 else { drop(at: 5 * Proto.w + 5); return }
        let k = 1 / tot.squareRoot()
        for i in 0..<re.count { re[i] *= k; im[i] *= k }
    }

    func step() {
        // coin: Grover diffusion on the 4 directions
        for s in 0..<Proto.n {
            var sr = 0.0, si = 0.0
            for d in 0..<4 { sr += re[s * 4 + d]; si += im[s * 4 + d] }
            for d in 0..<4 { re[s * 4 + d] = 0.5 * sr - re[s * 4 + d]; im[s * 4 + d] = 0.5 * si - im[s * 4 + d] }
        }
        // shift: move one pad in the facing direction; reflect at the walls
        var nr = [Double](repeating: 0, count: re.count), ni = nr
        for s in 0..<Proto.n {
            let x = s % Proto.w, y = s / Proto.w
            for d in 0..<4 {
                let nx = x + Self.dx[d], ny = y + Self.dy[d]
                if nx >= 0, nx < Proto.w, ny >= 0, ny < Proto.h {
                    let t = (ny * Proto.w + nx) * 4 + d
                    nr[t] += re[s * 4 + d]; ni[t] += im[s * 4 + d]
                } else {
                    let t = s * 4 + (d + 2) % 4
                    nr[t] += re[s * 4 + d]; ni[t] += im[s * 4 + d]
                }
            }
        }
        re = nr; im = ni
    }

    override func update(_ dt: Double) {
        super.update(dt)
        stepClock += min(dt, 0.2) * animSettings.speed
        while stepClock >= 0.22 { stepClock -= 0.22; step() }
        flashes.removeAll { Date().timeIntervalSince($0.t) > 0.5 }
    }

    override func draw(_ s: inout Screen) {
        let p = (0..<Proto.n).map { prob($0) }
        let pmax = max(p.max() ?? 1, 1e-9)
        for site in 0..<Proto.n {
            var sr = 0.0, si = 0.0
            for d in 0..<4 { sr += re[site * 4 + d]; si += im[site * 4 + d] }
            let hue = atan2(si, sr) / (2 * .pi)
            s.px[site] = hsv(hue, 1, pow(p[site] / pmax, 0.5))
        }
        for f in flashes {
            let age = Date().timeIntervalSince(f.t), k = max(0, 1 - age / 0.5)
            let c = f.hit ? RGB(255, 255, 255) : RGB(70, 70, 70)
            let base = s.px[f.idx]
            s.px[f.idx] = RGB(UInt8(Double(base.r) * (1 - k) + Double(c.r) * k),
                              UInt8(Double(base.g) * (1 - k) + Double(c.g) * k),
                              UInt8(Double(base.b) * (1 - k) + Double(c.b) * k))
        }
    }
}

// MARK: - Particle in a box (Schrödinger equation)

/// Real-time solution of the 2D Schrödinger equation (ħ = m = 1) with the staggered
/// leapfrog scheme. Brightness = probability, colour = phase of the wavefunction.
final class SchrodingerBox: Anim {
    override var title: String { "Particle in a Box" }
    override var hint: String {
        "A real quantum wave bouncing around a box. Brightness = probability, colour = phase. Press a pad to fire a particle from there toward the middle and watch the waves interfere. Try the double slit and the tunnel barrier."
    }
    var R = [Double](repeating: 0, count: Proto.n), I = [Double](repeating: 0, count: Proto.n)
    var V = [Double](repeating: 0, count: Proto.n)
    var shown: PotentialKind = .box
    var simClock = 0.0
    let dtSim = 0.05

    override func start() { setup(quantumSettings.potential) }

    func setup(_ k: PotentialKind) {
        shown = k
        R = [Double](repeating: 0, count: Proto.n); I = R
        V = [Double](repeating: 0, count: Proto.n)
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            let i = y * Proto.w + x
            switch k {
            case .box: break
            case .slit: if x == 6 && !(y == 3 || y == 4 || y == 7 || y == 8) { V[i] = 7 }
            case .barrier: if x == 6 { V[i] = 1.3 }
            case .bowl: let fx = Double(x) - 5.5, fy = Double(y) - 5.5; V[i] = 0.07 * (fx * fx + fy * fy)
            }
        } }
        if k == .bowl { launch(x: 3, y: 3, kx: 0, ky: 0) } else { launch(x: 2.5, y: 5.5, kx: 1.6, ky: 0) }
    }

    func launch(x: Double, y: Double, kx: Double, ky: Double) {
        let sigma = 1.4
        var pr = [Double](repeating: 0, count: Proto.n), pi = pr
        var norm = 0.0
        for j in 0..<Proto.h { for i in 0..<Proto.w {
            let dx = Double(i) - x, dy = Double(j) - y
            let a = exp(-(dx * dx + dy * dy) / (2 * sigma * sigma)), ph = kx * Double(i) + ky * Double(j)
            let idx = j * Proto.w + i
            pr[idx] = a * cos(ph); pi[idx] = a * sin(ph)
            norm += pr[idx] * pr[idx] + pi[idx] * pi[idx]
        } }
        let k = 1 / max(norm, 1e-9).squareRoot()
        for i in 0..<Proto.n { R[i] += pr[i] * k; I[i] += pi[i] * k }
    }

    override func onPress(_ x: Int, _ y: Int) {
        var dx = 5.5 - Double(x), dy = 5.5 - Double(y)
        let len = (dx * dx + dy * dy).squareRoot()
        if len < 0.5 { let a = Double.random(in: 0..<(2 * .pi)); dx = cos(a); dy = sin(a) } else { dx /= len; dy /= len }
        launch(x: Double(x), y: Double(y), kx: 1.6 * dx, ky: 1.6 * dy)
    }

    /// H f = -1/2 laplacian(f) + V f, with the wavefunction zero outside the board.
    func h(_ f: [Double], _ i: Int) -> Double {
        let x = i % Proto.w, y = i / Proto.w
        var sum = 0.0
        if x > 0 { sum += f[i - 1] }
        if x < Proto.w - 1 { sum += f[i + 1] }
        if y > 0 { sum += f[i - Proto.w] }
        if y < Proto.h - 1 { sum += f[i + Proto.w] }
        return 2 * f[i] - 0.5 * sum + V[i] * f[i]
    }

    func stepOnce() {
        var dR = [Double](repeating: 0, count: Proto.n)
        for i in 0..<Proto.n { dR[i] = h(I, i) }
        for i in 0..<Proto.n { R[i] += dtSim * dR[i] }
        var dI = [Double](repeating: 0, count: Proto.n)
        for i in 0..<Proto.n { dI[i] = h(R, i) }
        for i in 0..<Proto.n { I[i] -= dtSim * dI[i] }
    }

    override func update(_ dt: Double) {
        super.update(dt)
        if shown != quantumSettings.potential { setup(quantumSettings.potential) }
        simClock += min(dt, 0.2) * 3 * animSettings.speed
        var n = 0
        while simClock >= dtSim, n < 16 { simClock -= dtSim; stepOnce(); n += 1 }
        if n == 16 { simClock = 0 }
    }

    override func draw(_ s: inout Screen) {
        let p = (0..<Proto.n).map { R[$0] * R[$0] + I[$0] * I[$0] }
        let pmax = max(p.max() ?? 1, 1e-9)
        for i in 0..<Proto.n {
            let hue = atan2(I[i], R[i]) / (2 * .pi)
            var c = hsv(hue, 1, pow(p[i] / pmax, 0.5))
            if V[i] > 0.5 && shown != .bowl {  // draw walls
                let w = RGB(90, 90, 110)
                c = RGB(UInt8(Double(w.r) * 0.6 + Double(c.r) * 0.4), UInt8(Double(w.g) * 0.6 + Double(c.g) * 0.4),
                        UInt8(Double(w.b) * 0.6 + Double(c.b) * 0.4))
            }
            s.px[i] = c
        }
    }
}

// MARK: - Entangled pairs

/// Hidden pairs of entangled pads. Measuring one collapses both to the same random result.
final class EntangledPairs: Anim {
    override var title: String { "Entangled Pairs" }
    override var hint: String {
        "Pads shimmer in matching colours: each colour is an entangled pair. Press one to measure it. It randomly collapses to blue or amber, and its partner, wherever it is, instantly collapses to the same result. The pair re-entangles a few seconds later."
    }
    struct Pair { var a: Int, b: Int, hue: Double, phase: Double; var bit: Int?; var at = Date() }
    var pairs: [Pair] = []
    var which = [Int](repeating: -1, count: Proto.n)
    static let zero = RGB(0, 90, 255), one = RGB(255, 170, 0)

    override func start() {
        let pads = Array(0..<Proto.n).shuffled().prefix(24)
        pairs = []
        which = [Int](repeating: -1, count: Proto.n)
        for k in 0..<12 {
            let a = pads[pads.startIndex + 2 * k], b = pads[pads.startIndex + 2 * k + 1]
            pairs.append(Pair(a: a, b: b, hue: Double(k) / 12, phase: .random(in: 0..<(2 * .pi))))
            which[a] = k; which[b] = k
        }
    }

    override func onPress(_ x: Int, _ y: Int) {
        let k = which[y * Proto.w + x]
        guard k >= 0, pairs[k].bit == nil else { return }
        pairs[k].bit = Int.random(in: 0...1); pairs[k].at = Date()
    }

    override func update(_ dt: Double) {
        t += min(dt, 0.2)  // real time: this one has no speed slider
        for k in pairs.indices { if pairs[k].bit != nil, Date().timeIntervalSince(pairs[k].at) > 4 { pairs[k].bit = nil } }
    }

    override func draw(_ s: inout Screen) {
        for i in 0..<Proto.n { s.px[i] = RGB(4, 4, 10) }
        let now = Date()
        for p in pairs {
            let c: RGB
            if let bit = p.bit {
                let base = bit == 0 ? Self.zero : Self.one
                let age = now.timeIntervalSince(p.at), k = max(0, 1 - age / 0.4)
                c = RGB(UInt8(Double(base.r) * (1 - k) + 255 * k), UInt8(Double(base.g) * (1 - k) + 255 * k),
                        UInt8(Double(base.b) * (1 - k) + 255 * k))
            } else {
                let wave = 0.5 + 0.5 * sin(t * 2.5 + p.phase)
                c = hsv(p.hue + 0.05 * sin(t * 1.7 + p.phase), 1, 0.4 + 0.6 * wave)  // both pads share this, in sync
            }
            s.px[p.a] = c; s.px[p.b] = c
        }
    }
}
