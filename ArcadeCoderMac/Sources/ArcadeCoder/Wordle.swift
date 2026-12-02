import SwiftUI
import AppKit
import ArcadeKit

enum Mark { case none, absent, present, correct }

let answerWords = """
about above actor adult after again agent agree ahead alarm album alert alike alive allow alone along alter among angel anger angle angry apart apple apply arena argue arise armor array aside asset avoid awake award aware badly baker basic basin beach beard beast begin being belly below bench berry birth black blade blame blank blast blaze bleed blend bless blind block blood bloom board boost booth bound brain brake brand brave bread break breed brick bride brief bring broad broke brown brush build built bunch burst cabin cable candy carry catch cause chain chair chalk charm chart chase cheap check cheek cheer chest chief child chill choir chord civil claim class clean clear clerk click cliff climb clock close cloth cloud coach coast coral couch count court cover crack craft crane crash crazy cream crime crisp cross crowd crown crush curve cycle daily dance dealt death debut delay dense depth diary dirty dozen draft drain drama dream dress drift drink drive eagle early earth eight elbow elite empty enemy enjoy enter equal error event every exact exist extra faith false fancy fault feast fence fever fiber field fifth fifty fight final first flame flash fleet flesh float flood floor flour fluid focus force forge forth forty forum frame fresh front frost fruit funny ghost giant given glass globe glory grace grade grain grand grant grape graph grasp grass great green greet grief gross group grown guard guess guest guide habit happy harsh heart heavy hello hence honey honor horse hotel house human humor ideal image imply index inner input irony issue ivory jelly joint judge juice knife knock known label labor large laser later laugh layer learn lease least leave legal lemon level light limit linen liver lobby local logic loose lucky lunch magic major maker march match maybe mayor meant medal media melon mercy merge merit metal meter might minor minus mixed model money month moral motor mount mouse mouth movie music naive naval nerve never newly night noble noise north novel nurse ocean offer often olive onion opera orbit order other ought outer owner paint panel paper party pasta patch pause peace pearl phase phone photo piano piece pilot pitch pizza place plain plane plant plate plaza point polar pound power press price pride prime print prior prize proof proud prove pulse punch pupil queen quest quick quiet quite quote radar radio raise rally ranch range rapid ratio reach react ready realm rebel refer relax reply rider ridge right rigid risky rival river roast robot rocky rough round route royal rural salad sauce scale scare scene scope score scout seize sense serve seven shade shake shall shape share sharp sheep sheet shelf shell shift shine shirt shock shoot shore short shout sight silly since sixth skill sleep slice slide small smart smile smoke snake solar solid solve sorry sound south space spare speak speed spell spend spice spine split spoke spoon sport spray squad stack staff stage stair stake stamp stand stare start state steam steel steep stick still stock stone stood store storm story stove strap straw strip stuck study stuff style sugar suite sunny super sweet swept swift swing sword table taste teach teeth thank theme there thick thing think third those three threw throw thumb tiger tight timer title toast today token tooth topic total touch tough tower trace track trade trail train trait treat trend trial tribe trick tried troop truck truly trump trust truth twice twist ultra uncle under union unity until upper upset urban usage usual valid value vapor video vigor viral virus visit vital vivid vocal voice voter wagon waste watch water weigh weird wheat wheel where which while white whole whose widow width witch woman world worry worse worst worth would wound wrist write wrong yield young youth zebra
""".split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init).filter { $0.count == 5 }

/// Shared state between the Mac window (typing) and the board game (drawing).
final class WordleState: ObservableObject {
    @Published var answer = "crane"
    @Published var guesses: [[(Character, Mark)]] = []
    @Published var input = ""
    @Published var message = "Type a 5-letter word and press Return"
    @Published var finishedAt: Date?
    @Published var keyMarks: [Character: Mark] = [:]
    static let maxGuesses = 6

    var won: Bool { guesses.last?.allSatisfy { $0.1 == .correct } ?? false }
    var lost: Bool { !won && guesses.count >= Self.maxGuesses }
    var over: Bool { won || lost }

    func newGame() {
        answer = answerWords.randomElement()!
        guesses = []; input = ""; keyMarks = [:]; finishedAt = nil
        message = "Type a 5-letter word and press Return"
    }

    static func evaluate(_ guess: String, _ answer: String) -> [(Character, Mark)] {
        let g = Array(guess), a = Array(answer)
        var marks = [Mark](repeating: .absent, count: 5)
        var pool: [Character: Int] = [:]
        for i in 0..<5 {
            if g[i] == a[i] { marks[i] = .correct } else { pool[a[i], default: 0] += 1 }
        }
        for i in 0..<5 where marks[i] != .correct {
            if let n = pool[g[i]], n > 0 { marks[i] = .present; pool[g[i]] = n - 1 }
        }
        return (0..<5).map { (g[$0], marks[$0]) }
    }

    static func isWord(_ w: String) -> Bool {
        if answerWords.contains(w) { return true }
        let r = NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false,
                                                    inSpellDocumentWithTag: 0, wordCount: nil)
        return r.location == NSNotFound
    }

    func submit() {
        guard !over else { return }
        let w = input.lowercased()
        guard w.count == 5 else { message = "Need 5 letters"; return }
        guard Self.isWord(w) else { message = "\(input.uppercased()) isn't in the dictionary"; return }
        let result = Self.evaluate(w, answer)
        guesses.append(result); input = ""
        for (c, m) in result {
            let old = keyMarks[c] ?? .none
            if rank(m) > rank(old) { keyMarks[c] = m }
        }
        if won { message = "Solved in \(guesses.count)! Press any pad, click the board or hit Space for a new word."; finishedAt = Date() }
        else if lost { message = "The word was \(answer.uppercased()). Press any pad, click the board or hit Space for a new word."; finishedAt = Date() }
        else { message = "\(Self.maxGuesses - guesses.count) guesses left" }
    }
    private func rank(_ m: Mark) -> Int { switch m { case .none: 0; case .absent: 1; case .present: 2; case .correct: 3 } }
}

let wordleState = WordleState()

/// Wordle on the board: one pad per letter, spaced out so each guess reads as a row.
final class Wordle: Game {
    override var title: String { "Wordle" }
    override var hint: String { "Guess the 5-letter word in 6 tries. Green = right letter, right spot. Yellow = in the word, wrong spot. Grey = not in the word." }
    override var restartDelay: Double { 0.1 }
    static let green = RGB(0, 200, 0), yellow = RGB(235, 170, 0), grey = RGB(45, 45, 55)
    static let typed = RGB(140, 140, 160), empty = RGB(10, 10, 18)

    // keep a game in progress when you switch away and back; start fresh after a finished one
    override func start() { if wordleState.over || wordleState.guesses.isEmpty { wordleState.newGame() } }
    override var score: Int? { wordleState.guesses.count }
    override var finalScore: Int? { wordleState.won ? wordleState.guesses.count : nil }
    override var lowerIsBetter: Bool { true }
    override var scoreLabel: String { "Guesses" }

    override func update(_ dt: Double) {
        if wordleState.over { end(won: wordleState.won) }
    }

    override func draw(_ s: inout Screen) {
        let st = wordleState
        s.clear()
        for r in 0..<WordleState.maxGuesses {
            for c in 0..<5 {
                let x = 1 + 2 * c, y = 2 * r
                var color = Self.empty
                if r < st.guesses.count {
                    switch st.guesses[r][c].1 {
                    case .correct: color = Self.green
                    case .present: color = Self.yellow
                    default: color = Self.grey
                    }
                } else if r == st.guesses.count, c < st.input.count { color = Self.typed }
                s.set(x, y, color)
            }
        }
        if st.won { for y in 0..<Proto.h { s.set(11, y, Self.green) } }
        else if st.lost { for y in 0..<Proto.h { s.set(11, y, RGB(220, 0, 0)) } }
    }
}

struct WordleControls: View {
    @ObservedObject var st: WordleState
    @FocusState private var focused: Bool
    static let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]

    func color(_ m: Mark) -> Color {
        switch m {
        case .correct: .green
        case .present: .yellow
        case .absent: Color.gray.opacity(0.35)
        case .none: Color.gray.opacity(0.75)
        }
    }
    func tile(_ ch: String, _ m: Mark) -> some View {
        Text(ch).font(.system(.title2, design: .rounded).bold()).foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(color(m), in: RoundedRectangle(cornerRadius: 6))
    }

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 4) {
                ForEach(0..<WordleState.maxGuesses, id: \.self) { r in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { c in
                            if r < st.guesses.count { tile(String(st.guesses[r][c].0).uppercased(), st.guesses[r][c].1) }
                            else if r == st.guesses.count, c < st.input.count {
                                tile(String(Array(st.input.uppercased())[c]), .none)
                            } else { tile("", .none).opacity(0.25) }
                        }
                    }
                }
            }
            TextField("Type your guess…", text: $st.input)
                .textFieldStyle(.roundedBorder).font(.title3).frame(maxWidth: 260)
                .focused($focused).disabled(st.over)
                .onChange(of: st.input) { v in
                    let f = String(v.uppercased().filter { $0.isLetter && $0.isASCII }.prefix(5))
                    if f != v { st.input = f }
                }
                .onSubmit { st.submit(); focused = true }
                .onAppear { focused = true }
            Text(st.message).font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 3) {
                ForEach(Self.rows, id: \.self) { row in
                    HStack(spacing: 3) {
                        ForEach(Array(row), id: \.self) { ch in
                            Text(String(ch)).font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 24, height: 26)
                                .background(color(st.keyMarks[Character(ch.lowercased())] ?? .none), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
        }.padding(.bottom, 4)
    }
}
