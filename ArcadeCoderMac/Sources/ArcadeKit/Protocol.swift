import Foundation
import CZlib

/// Stock-firmware BLE protocol for the Arcade Coder.
/// Reverse-engineering credit: the awesome-arcade-coder community and LightyCoderDoodad.
public enum Proto {
    public static let serviceUUID = "778D5426-FA29-4363-91FD-A9F5CFCFCE85"
    public static let commandChar = "E18D056B-7DAE-49C1-B5F2-17684801E446"
    public static let callbackChar = "21ACB4A0-24D0-42F4-8E61-C827DAF68D12"

    public static let w = 12, h = 12, n = 144
    /// What a physical press paints onto the board's canvas (device byte order).
    public static let brush: [UInt8] = [5, 20, 220]

    static func varint(_ value: Int) -> [UInt8] {
        var v = value, out: [UInt8] = []
        while true {
            let byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { out.append(byte | 0x80) } else { out.append(byte); return out }
        }
    }
    static func fieldVarint(_ num: Int, _ value: Int) -> [UInt8] { varint(num << 3) + varint(value) }
    static func fieldLen(_ num: Int, _ payload: [UInt8]) -> [UInt8] {
        varint((num << 3) | 2) + varint(payload.count) + payload
    }
    static func fieldF32(_ num: Int, _ value: Float) -> [UInt8] {
        var bits = value.bitPattern.littleEndian
        return varint((num << 3) | 5) + withUnsafeBytes(of: &bits) { Array($0) }
    }

    public static func startBuiltin(_ module: String, timing: Float = 1.0) -> Data {
        let payload = fieldLen(1, Array(module.utf8)) + fieldF32(2, timing)
        return Data(fieldVarint(1, 2) + fieldLen(4, payload))
    }

    public static func deflateHuffmanOnly(_ input: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: input.count + 256)
        var len = 0
        let rc = ac_deflate_huffman(input, input.count, &out, out.count, &len)
        precondition(rc == 0, "deflate failed")
        return Array(out[0..<len])
    }

    public static func inflateRaw(_ input: [UInt8]) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: 2048)
        var len = 0
        guard ac_inflate_raw(input, input.count, &out, out.count, &len) == 0 else { return nil }
        return Array(out[0..<len])
    }

    /// Command type 4 (paint), frame mode, from 432 device-order bytes.
    public static func paintFrame(_ deviceRGB: [UInt8]) -> Data {
        precondition(deviceRGB.count == n * 3)
        let canvas = [UInt8(w), UInt8(h)] + deflateHuffmanOnly(deviceRGB)
        let payload = fieldVarint(1, 0) + fieldLen(2, canvas)
        return Data(fieldVarint(1, 4) + fieldLen(7, payload))
    }

    /// Find a 12x12 compact canvas anywhere in a notification and inflate it.
    public static func extractCanvas(_ data: [UInt8]) -> [UInt8]? {
        guard data.count > 2 else { return nil }
        for i in 0..<(data.count - 2) where data[i] == UInt8(w) && data[i + 1] == UInt8(h) {
            if let raw = inflateRaw(Array(data[(i + 2)...])), raw.count == n * 3 { return raw }
        }
        return nil
    }

    /// Pad indices pressed, found by diffing the notified canvas against recently sent frames.
    public static func decodePresses(_ notification: [UInt8], sentFrames: [[UInt8]]) -> [Int] {
        guard let canvas = extractCanvas(notification) else { return [] }
        var best: [Int]? = nil
        for frame in sentFrames.reversed() {
            let changed = (0..<n).filter { i in
                canvas[i*3..<i*3+3] != frame[i*3..<i*3+3]
            }
            if best == nil || changed.count < best!.count { best = changed }
        }
        guard let b = best, !b.isEmpty, b.count <= 4 else { return [] }
        return b.filter { Array(canvas[$0*3..<$0*3+3]) == brush }
    }
}
