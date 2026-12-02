import Foundation
import ArcadeKit

let frame = [UInt8](0...255) + [UInt8](repeating: 0, count: 176)
let wantStart = "0802220c0a057061696e74150000803f"
let wantFrame = "08043ad802080012d3020c0c05c1030010000000a0b66ddbb66ddbb66ddbb66ddbb66ddbb65102040c143848d060c143840c153a4cd870e123448c14394ad468d163c48c153b4edc78f113244c943849d264c953a44c953a4dda74e93364cc94394bd66cd973e4cc953b4fde7cf90b142c54b848d162c54b942c55ba4cd972e52b54ac54b94ad56ad56bd4ac55bb4edd7af51b346cd4b849d366cd5bb46cd5ba4ddb76ed3b74ecd4b94bd76edd7bf4ecd5bb4fdf7efd070c1c3478c8d061c3478c1c357accd871e3274c9c3479cad469d367cc9c357bcedc79f3172c5cb478c9d265cb57ac5cb57acdda75eb376cdcb479cbd66ddb77ecdcb57bcfde7dfb0f1c3c74f8c8d163c74f9c3c75faccd973e72f5cbc74f9cad56bd76fdcbc75fbcedd7bf71f3c7cf4f8c9d367cf5fbc7cf5facddb77ef3f7cfcf4f9cbd76fdf7ffcfcf5fbcfdf7f00000000000000000000000000000000000000000000ff01"
func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

var ok = true
func check(_ name: String, _ cond: Bool) { print(cond ? "PASS" : "FAIL", name); if !cond { ok = false } }

check("start paint command matches Python", hex(Proto.startBuiltin("paint")) == wantStart)
check("paint frame matches Python byte-for-byte", hex(Proto.paintFrame(frame)) == wantFrame)

// round trip: compact canvas inside a fake notification
let canvas = Proto.paintFrame(frame)
check("extractCanvas round-trips", Proto.extractCanvas([0x01, 0x02] + [UInt8](canvas)) == frame)

// press decode: board echoes our frame with pad 7 painted in the brush colour
var echoed = frame
echoed.replaceSubrange(7*3..<7*3+3, with: Proto.brush)
let note = [UInt8(12), UInt8(12)] + Proto.deflateHuffmanOnly(echoed)
check("decodePresses finds pad 7", Proto.decodePresses(note, sentFrames: [frame]) == [7])
check("decodePresses ignores unchanged canvas", Proto.decodePresses([12, 12] + Proto.deflateHuffmanOnly(frame), sentFrames: [frame]).isEmpty)
exit(ok ? 0 : 1)
