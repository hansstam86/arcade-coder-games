import Foundation

/// The shared win / lose sequence every game gets on the board.
enum EndScreen {
    static let digits: [[String]] = [
        ["111", "101", "101", "101", "111"], ["010", "110", "010", "010", "111"],
        ["111", "001", "111", "100", "111"], ["111", "001", "111", "001", "111"],
        ["101", "101", "111", "001", "001"], ["111", "100", "111", "001", "111"],
        ["111", "100", "111", "101", "111"], ["111", "001", "010", "100", "100"],
        ["111", "101", "111", "101", "111"], ["111", "101", "111", "001", "111"],
    ]
    static let tick = ["00000", "00001", "00010", "10100", "01000"]
    static let cross = ["10001", "01010", "00100", "01010", "10001"]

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
        return RGB(UInt8(max(0, min(1, r)) * 255), UInt8(max(0, min(1, g)) * 255), UInt8(max(0, min(1, b)) * 255))
    }

    static func mix(_ a: RGB, _ b: RGB, _ k: Double) -> RGB {
        let k = max(0, min(1, k))
        return RGB(UInt8(Double(a.r) * (1 - k) + Double(b.r) * k), UInt8(Double(a.g) * (1 - k) + Double(b.g) * k),
                   UInt8(Double(a.b) * (1 - k) + Double(b.b) * k))
    }

    /// Cheap per-pad, per-frame pseudo-random number for sparkles.
    static func noise(_ x: Int, _ y: Int, _ frame: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663 ^ frame &* 83_492_791)
        h ^= h >> 13; h &*= 0x5bd1_e995; h ^= h >> 15
        return Double(h % 1000) / 1000
    }

    /// Win: a rainbow ripple bursts out from the middle with sparkles. Lose: the board fades to red.
    static func celebrate(_ s: inout Screen, _ outcome: Outcome, progress p: Double, from frozen: Screen) {
        let frame = Int(p * 40)
        for y in 0..<Proto.h { for x in 0..<Proto.w {
            let fx = Double(x) - 5.5, fy = Double(y) - 5.5
            let d = (fx * fx + fy * fy).squareRoot()
            switch outcome {
            case .win:
                let ring = max(0, 1 - abs(d - p * 11) / 1.8)
                var c = hsv(atan2(fy, fx) / (2 * .pi) + p * 1.5 - d / 14, 1, 0.3 + 0.7 * ring)
                if noise(x, y, frame) > 0.93 { c = RGB(255, 255, 255) }
                s.set(x, y, c)
            case .lose:
                let pulse = 0.55 + 0.45 * cos(p * 3 * .pi)
                s.set(x, y, mix(frozen.get(x, y), RGB(UInt8(170 * pulse), 0, 0), min(1, p * 1.6)))
            }
        } }
    }

    /// The result: score in big digits (or a tick / cross), gold sparkles for a new best,
    /// and a pulsing "play again" arrow once a press will restart.
    static func result(_ s: inout Screen, _ info: EndInfo, time t: Double) {
        let win = info.outcome == .win
        s.clear(win ? RGB(0, 0, 6) : RGB(22, 0, 0))
        let main: RGB = info.newBest
            ? mix(RGB(255, 170, 0), RGB(255, 240, 120), 0.5 + 0.5 * sin(t * 6))
            : (win ? RGB(0, 230, 90) : RGB(255, 70, 70))

        if let score = info.score {
            let text = String(min(score, 999))
            let width = text.count * 4 - 1
            var x0 = (Proto.w - width) / 2
            for ch in text {
                let glyph = digits[Int(String(ch))!]
                for (r, row) in glyph.enumerated() { for (c, bit) in row.enumerated() where bit == "1" { s.set(x0 + c, 3 + r, main) } }
                x0 += 4
            }
        } else {
            let glyph = win ? tick : cross
            for (r, row) in glyph.enumerated() { for (c, bit) in row.enumerated() where bit == "1" { s.set(4 + c, 3 + r, main) } }
        }

        if info.newBest {  // gold sparkles across the top
            let frame = Int(t * 8)
            for x in 0..<Proto.w { for y in 0..<2 where noise(x, y, frame) > 0.55 { s.set(x, y, RGB(255, 200, 40)) } }
        }
        if info.canRestart {  // ▶ play again
            let k = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 5))
            let c = RGB(0, UInt8(255 * k), UInt8(120 * k))
            for y in 9...11 { s.set(5, y, c) }
            s.set(6, 10, c)
        }
    }
}
