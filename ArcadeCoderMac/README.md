# Arcade Coder for Mac

A native macOS app (SwiftUI + CoreBluetooth) for the Tech Will Save Us **Arcade Coder**,
the 12×12 RGB button matrix. It talks to the **stock firmware** over Bluetooth LE with no
Python, no bundle tricks and no reflashing. The window shows a virtual board you can click
that mirrors the real one, so every game also works with no hardware connected.

## Build and run

Needs macOS 13+ and a Swift 5.9+ toolchain (Xcode or just the Command Line Tools).

```bash
cd ArcadeCoderMac
./scripts/build_app.sh        # builds a release binary and wraps it in ArcadeCoder.app (ad-hoc signed)
open ArcadeCoder.app
```

On first launch macOS asks for **Bluetooth** permission. If you declined, enable it in
System Settings → Privacy & Security → Bluetooth. Power on the board (it advertises as
`Gamer-TSW`); the app connects automatically and remembers it. The status line at the bottom
of the window shows the connection state, with Connect / Disconnect buttons.

**The board accepts one Bluetooth connection at a time.** Quit the Python ArcadeOS (or any
other client) before starting this app.

## Games

The sidebar has three items: **Animations** (quantum and colour), **Games**, and **Text**. Animations and Games each show a picker at the top of their page. A one-line how-to-play appears under the board.

| Game | How to play |
|---|---|
| **Quantum Walk** | A real 2D quantum walk. Brightness = probability, colour = quantum phase. In *Look* mode press a pad to ask "is the particle here?": a yes collapses it there, a no reshapes the wave around the hole. *Drop* mode places the particle where you press. |
| **Particle in a Box** | A live Schrödinger-equation simulation. Press a pad to fire a particle toward the middle and watch the waves interfere. Setups: empty box, double slit, tunnel barrier, bowl. |
| **Entangled Pairs** | Twelve hidden entangled pairs shimmer in matching colours. Measure one and it collapses to blue or amber, and its partner instantly collapses to the same result. |
| **Rainbow Wave** | A flowing rainbow animation (swirl by default). Pick a style (diagonal, sideways, rings, swirl), set speed and size, and press any pad to send a ripple across the board. |
| **Plasma** | Slow swirling colour clouds. Press a pad to shake up the pattern. |
| **Kaleidoscope** | A mirrored, ever-changing pattern. Press a pad to change its shape. |
| **Lava Lamp** | Glowing blobs drift and merge. Press a pad to drop a new blob. |
| **Fireworks** | Fireworks burst by themselves. Press a pad to launch one there. |
| **Galaxy** | A turning spiral galaxy with twinkling stars. Press a pad to change the arm count. |
| **Colour Flood** | Make the whole square one colour in 22 moves. Press any pad: the top-left blob takes that pad's colour and swallows touching pads of the same colour. |
| **Memory Match** | Flip cards to find the 8 matching colour pairs. |
| **Lights Out** | Turn off every light. Pressing a light flips it and its four neighbours. Always solvable. |
| **Snake** | Press where you want the snake to go. Eat the pink food, wrap around the edges, don't bite yourself. |
| **Breakout** | Press anywhere to move the paddle there. Bounce the ball into the bricks, 3 lives. |
| **Whack-a-Mole** | Press the colourful moles before they hide. 45 seconds. |
| **Simon** | Watch the four colour blocks light up, then press them in the same order. Each round adds one more. White dots in the middle count rounds. |
| **Text** | Type a message in the box and it scrolls across the board in a 3×5 pixel font. Rainbow or solid colour, adjustable speed. |
| **Wordle** | Type guesses on the Mac keyboard (checked against the macOS dictionary). The board shows green / yellow / grey feedback, one pad per letter. |
| **Tetris** | Press the left third to move left, the right third to move right, the middle to rotate. In the window: arrows move and rotate, Down soft-drops, Space hard-drops. |
| **Minesweeper** | Press pads to uncover them. Colours are neighbour-mine counts (blue 1, green 2, yellow 3, orange 4). 18 mines; the first press is safe. Right-click (or Control-click) in the window to flag a mine. |
| **Chase** | Press the green pad as fast as you can. |

## Winning and losing

Every game ends the same way on the board:

1. **Reveal** (about 1 s): the game shows how it ended, such as the mines in Minesweeper or the snake flashing red.
2. **Celebrate** (about 2 s): a win bursts into a rainbow ripple with sparkles; a loss fades the board to red.
3. **Result**: your score in big digits (or a ✓ / ✗), with gold sparkles across the top for a new best.
   A pulsing green ▶ means **press any pad to play again** (or click the board, or hit Space in the window).
   It also restarts by itself after 15 seconds.

The window shows a matching banner under the board.

## In the window

- **Click** the virtual board to press pads (a press fires on mouse-down). **Right-click** or **Control-click** is a second kind of press; Minesweeper uses it for flags.
- **Arrow keys and Space** go to the game when it uses them: Tetris, Snake and Breakout. They're ignored while you're typing in a text field.
- **Score and best:** games with a score show it under the board, with your best (kept between launches).
- **Brightness** slider in the bottom bar: left dims, right lifts dim colours so they show up on the LEDs.
- The app **remembers** the last game or animation and all its settings, and **quits when you close the window**, so the board is free for other apps.

## Add your own game

A game is a subclass of `Game` (see [Game.swift](Sources/ArcadeKit/Game.swift)):

```swift
final class Blink: Game {
    override var title: String { "Blink" }
    override var hint: String { "Press any pad to make it green." }
    var lit = Set<Int>()
    override func onPress(_ x: Int, _ y: Int) { lit.insert(y * Proto.w + x) }
    override func draw(_ s: inout Screen) {
        s.clear()
        for i in lit { s.px[i] = RGB(0, 255, 0) }
    }
}
```

Then add `GameEntry(id: "Blink") { Blink() }` to `catalog` in
[App.swift](Sources/ArcadeCoder/App.swift). Coordinates are display RGB with (0,0) at the
top-left. Call `end(won: true)` / `end(won: false)` to finish a round with the shared win / lose screen
(plain `end()` restarts quietly after `restartDelay`). Optional extras:
`onKey(_:)` for arrow keys and Space, `onSecondaryPress` for right-click, and `score` /
`finalScore` / `lowerIsBetter` / `scoreLabel` to get a score line and a saved best.

## How it works

- `Sources/ArcadeKit/Protocol.swift` is a Swift port of the repo's Python protocol:
  protobuf commands, a 12×12 compact canvas, and press decoding (diff the canvas the board
  notifies against the frames we sent; the pixel that turned `(5,20,220)` was pressed).
- Frames use **Huffman-only raw DEFLATE** because the stock inflater corrupts LZ77
  back-references. `Sources/CZlib` is a tiny C shim over the system zlib with
  `Z_HUFFMAN_ONLY`, so the output is identical to Python's.
- `BoardLink.swift` handles scanning, connecting and reconnecting. Writes are
  **with response** (CoreBluetooth silently drops the other kind on these
  characteristics) and are limited to about 5 frames/s, since faster sustained writes drop
  the connection. The on-screen board is not limited, so it looks smoother than the LEDs.
- Red and blue are swapped on the hardware; `Screen.deviceBytes` handles it.

### Check the protocol

```bash
swift run ProtoCheck
```

Verifies the start command and a full frame match the Python output byte for byte, and that
press decoding works.

## Layout

```
ArcadeCoderMac/
  Package.swift
  scripts/build_app.sh        build + bundle + ad-hoc sign
  Sources/
    CZlib/                    C shim: raw deflate (Huffman-only) / inflate
    ArcadeKit/                Protocol, Game engine, BoardLink (CoreBluetooth)
    ArcadeCoder/              the app: UI, games
    ProtoCheck/               protocol self-check
```

## Troubleshooting

- **"Bluetooth permission denied"**: enable it for Arcade Coder in System Settings.
- **Stuck scanning**: make sure the board is on, and that no other app (ArcadeOS, the web
  Studio) is connected to it. After 15 seconds the status line says so.
- **Board froze but the app says connected**: the app now notices a write that never
  completes (3 s) and reconnects by itself.
- **Board shows nothing after switching tools**: the firmware can wedge when modules are
  switched; power-cycle the board.

Protocol reverse-engineering credit: the
[awesome-arcade-coder](https://github.com/padraigfl/awesome-arcade-coder) community and
[LightyCoderDoodad](https://github.com/diggedypomme/LightyCoderDoodad).
