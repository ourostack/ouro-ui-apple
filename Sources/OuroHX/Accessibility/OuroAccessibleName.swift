import Foundation

// Ouro HX's accessible-name rule, ported from ouro-ui-core's src/accessible-name.mts (released as
// dist/hx/ouro-accessible-name.mts): what a name must be before a screen reader speaks it or voice control listens for
// it. Its page is core's standard/hx/accessible-names.md, its claim is `name.well-formed`, and every case in core's
// accessible-names.cases.json (vendored in Tests/OuroHXTests/Specs) passes here (AccessibleNameTests). Decision:
// docs/decisions/2026-12-14-accessible-names.md.

/// Ouro HX's accessible-name rule (core claim `name.well-formed`): a name is one line, holds at least one letter or
/// number, includes the words a person sees on the control, so Voice Control can say them, and never holds a machine id.
///
/// Every Ouro HX control checks its name where it is built (``check(_:visible:as:file:line:)``): in a debug build, a
/// name that breaks the rule fails an assertion with the rule's message. Check your own control's name the same way:
///
/// ```swift
/// OuroAccessibleName.check(row.title, as: "RecipeRow's title")
/// OuroAccessibleName.problems("×")                          // [.noLetterOrNumber]
/// OuroAccessibleName.problems("Remove", visible: "Delete")  // [.visibleWordsMissing]
/// ```
///
/// A control that can show no words, such as an icon-only ``OuroButton``, takes its name as a parameter it can't be
/// built without (``OuroButton/init(name:tone:variant:size:shape:fullWidth:role:loading:loadingLabel:haptic:action:label:)``),
/// and a close control's name has a well-formed default ("Close", "Dismiss") an app may replace but never leave out.
public enum OuroAccessibleName {
    /// What can be wrong with an accessible name, in the order the rule checks it. The raw value is core's id for it
    /// (core's `NameProblem`).
    public enum Problem: String, Sendable, CaseIterable {
        /// Missing, or only spaces: a screen reader says only what kind of thing it is.
        case empty
        /// A line break, a tab or another control character.
        case notOneLine = "not-one-line"
        /// No letter or number in any script: symbols only, such as "×".
        case noLetterOrNumber = "no-letter-or-number"
        /// A GUID, a hex id or a token, which no person can read or say.
        case machineID = "machine-id"
        /// The words the control shows aren't in the name, in their order (WCAG 2.5.3, Label in Name).
        case visibleWordsMissing = "visible-words-missing"
    }

    /// A machine id found in text: its kind, as Ouro check's `machine-id` rule names it, and the id. Core's `MachineId`.
    public struct MachineID: Sendable, Equatable {
        /// The kind of id, as the rule's messages name it.
        public enum Kind: String, Sendable, CaseIterable {
            case guid = "a GUID"
            case hex = "a hex id"
            case token = "a token"
        }

        public let kind: Kind
        public let id: String

        public init(kind: Kind, id: String) {
            self.kind = kind
            self.id = id
        }
    }

    // MARK: The rule

    /// Every way a name breaks the rule, in order; empty when it is well formed. `visible` is the words the control
    /// shows, when it shows any: the name includes them, in their order, so a person using voice control can say what
    /// they see. A missing or empty name has only that problem. Core's `nameProblems`.
    public static func problems(_ name: String?, visible: String? = nil) -> [Problem] {
        guard let name, !name.unicodeScalars.allSatisfy(isSpace) else { return [.empty] }
        var problems: [Problem] = []
        if name.unicodeScalars.contains(where: breaksLine) { problems.append(.notOneLine) }
        if !name.unicodeScalars.contains(where: isSayable) { problems.append(.noLetterOrNumber) }
        if machineID(in: name) != nil { problems.append(.machineID) }
        if let visible, !includes(words(name), words(visible)) { problems.append(.visibleWordsMissing) }
        return problems
    }

    /// What is wrong with a name, as sentences a developer reads, each with its fix; nil when it is well formed. It reads
    /// after the name's own field: `label is empty, so a screen reader says only what kind of thing it is. Fix: …`.
    /// Core's `nameFault`, word for word.
    public static func fault(_ name: String?, visible: String? = nil) -> String? {
        let said = problems(name, visible: visible).map { problem -> String in
            switch problem {
            case .empty:
                return "is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does."
            case .notOneLine:
                return "breaks the line or holds a tab or another control character. Fix: one line of plain words."
            case .noLetterOrNumber:
                return "holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as \"Close\" for ×."
            case .machineID:
                let found = machineID(in: name ?? "")
                return "holds \(found?.kind.rawValue ?? "a machine id"), \(quoted(found?.id ?? "")), which no person can read or say (standard/hx/machine-ids.md). Fix: the thing's name, a title or plain words; keep the id in code."
            case .visibleWordsMissing:
                return "leaves out \(quoted(visible ?? "")), the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."
            }
        }
        return said.isEmpty ? nil : said.enumerated().map { $0.offset == 0 ? $0.element : "It also \($0.element)" }.joined(separator: " ")
    }

    /// Checks a name where its control is built: in a debug build, a name that breaks the rule fails an assertion that
    /// says whose name it is, what is wrong and how to fix it, such as `OuroBanner's dismissLabel "×" holds no letter or
    /// number, …`. `what` says whose name it is, as a developer finds it in code. A release build checks nothing.
    /// `visible` is the words the control shows, when they aren't the name itself.
    public static func check(_ name: String, visible: String? = nil, as what: String, file: StaticString = #fileID, line: UInt = #line) {
        assert(passes(name, visible: visible, as: what), "\(what) \(quoted(name)) \(fault(name, visible: visible) ?? "")", file: file, line: line)
    }

    /// Hears what ``check(_:visible:as:file:line:)`` says of each bad name, in place of its assertion, so the kit's own
    /// tests can build every control with a bad name and read what each says, in one process.
    @TaskLocal package static var heard: (@Sendable (String) -> Void)? = nil

    /// Whether a checked name lets the build go on: it is well formed, or a test hears its fault (``heard``).
    private static func passes(_ name: String, visible: String?, as what: String) -> Bool {
        guard let fault = fault(name, visible: visible) else { return true }
        guard let heard else { return false }
        heard("\(what) \(quoted(name)) \(fault)")
        return true
    }

    /// The first machine id in some text, or nil (core's standard/hx/machine-ids.md): a GUID; a hex run of 7 or more
    /// characters with a letter and a digit, such as a commit hash; or a token of 20 or more letters and digits that
    /// switches between lowercase, uppercase and digits as a random string does. A colour (`#3b82f6`), a version, a path
    /// and a slug with a word in it pass. Core's `machineIdIn`: Ouro check's detectors, read code unit by code unit as
    /// JavaScript's regular expressions read them.
    public static func machineID(in text: String) -> MachineID? {
        let u = Array(text.utf16)
        if let guid = firstGUID(u) { return MachineID(kind: .guid, id: string(u[guid])) }
        if let hex = firstHex(u) { return MachineID(kind: .hex, id: string(u[hex])) }
        for run in tokenRuns(u) {
            let t = Array(u[run])
            if !t.contains(where: isDigit) || !t.contains(where: isLower) || !t.contains(where: isUpper) { continue }
            if t.contains(slash), !t.contains(where: { $0 == plus || $0 == equals }) { continue }
            if t.contains(where: { $0 == hyphen || $0 == underscore }),
               t.split(omittingEmptySubsequences: false, whereSeparator: { $0 == hyphen || $0 == underscore })
                .contains(where: { $0.count >= 4 && $0.allSatisfy(isLetter) }) { continue }
            func kind(_ c: UInt16) -> Int { isDigit(c) ? 0 : isLower(c) ? 1 : isUpper(c) ? 2 : 3 }
            var switches = 0
            for i in 1..<t.count where kind(t[i]) != kind(t[i - 1]) { switches += 1 }
            if switches >= 6, Double(switches) / Double(t.count) >= 0.3 { return MachineID(kind: .token, id: string(t[...])) }
        }
        return nil
    }

    /// The words voice control listens for in some text, in order: W3C's label-in-name algorithm (ACT rule 2ee8b8), in
    /// the order axe-core runs it, made to give the same words on every kit. A symbol (™, ©, an emoji) becomes a space
    /// first, so it never turns into letters. Then the text is put in Unicode's NFKD form and lowercased, with ß read as
    /// ss, final ς as σ and dotless ı as i, as axe-core's case folding reads them; words in round brackets are left out,
    /// as people don't usually say them; and combining marks are dropped, so an accent, a point or a vowel sign doesn't
    /// change a word. A run of letters that have case, and digits, is a word. A letter of a script without case
    /// (Chinese, Japanese, Thai, Hebrew, Arabic) is a word by itself, and anything else ends a word. Core's `nameWords`.
    public static func words(_ text: String) -> [String] {
        var spaced = String.UnicodeScalarView()
        for s in text.unicodeScalars { spaced.append(isSymbol(s) ? " " : s) }
        // Lowercased scalar by scalar, as JavaScript's toLowerCase maps each one; it also writes a final ς for Σ at a
        // word's end, which the next step reads as σ anyway, so the two agree.
        var folded: [Unicode.Scalar] = []
        for s in String(spaced).decomposedStringWithCompatibilityMapping.unicodeScalars {
            for l in s.properties.lowercaseMapping.unicodeScalars {
                switch l.value {
                case 0x00DF: folded += ["s", "s"]
                case 0x03C2: folded.append("\u{03C3}")
                case 0x0131: folded.append("i")
                default: folded.append(l)
                }
            }
        }
        folded = withoutBrackets(folded)
        var words: [String] = []
        var word = String.UnicodeScalarView()
        func end() {
            if !word.isEmpty { words.append(String(word)) }
            word = String.UnicodeScalarView()
        }
        for c in folded where !isMark(c) {
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .decimalNumber, .letterNumber, .otherNumber:
                word.append(c)
            case .modifierLetter, .otherLetter:
                end()
                words.append(String(c))
            default:
                end()
            }
        }
        end()
        return words
    }

    // MARK: Comparing words

    /// Whether `want` appears in `have` as a run of whole words, in its order; nothing to want is always there. Words
    /// compare scalar by scalar, as JavaScript's `===` compares them.
    static func includes(_ have: [String], _ want: [String]) -> Bool {
        guard want.count <= have.count else { return false }
        for i in 0...(have.count - want.count) where want.indices.allSatisfy({ have[i + $0].unicodeScalars.elementsEqual(want[$0].unicodeScalars) }) {
            return true
        }
        return false
    }

    /// Words in round brackets, brackets and all, become a space, innermost first, until none is left. Core's
    /// `/\([^()]*\)/g`, run until the text stops changing.
    static func withoutBrackets(_ text: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var text = text
        while true {
            var out: [Unicode.Scalar] = []
            var changed = false
            var i = 0
            while i < text.count {
                if text[i] == "(", let next = text[(i + 1)...].firstIndex(where: { $0 == "(" || $0 == ")" }), text[next] == ")" {
                    out.append(" ")
                    i = next + 1
                    changed = true
                } else {
                    out.append(text[i])
                    i += 1
                }
            }
            if !changed { return text }
            text = out
        }
    }

    // MARK: What each character is

    /// JavaScript's `trim()` whitespace: a space of any width, a tab, a line or paragraph break, and the byte order mark.
    static func isSpace(_ s: Unicode.Scalar) -> Bool {
        [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x2028, 0x2029, 0xFEFF].contains(s.value) || s.properties.generalCategory == .spaceSeparator
    }

    /// A line break, a tab or another control character (`\p{Cc}`, `\p{Zl}`, `\p{Zp}`): a name is read as one line.
    static func breaksLine(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        default: false
        }
    }

    /// A letter or a number, in any script (`\p{L}`, `\p{N}`): something a screen reader reads as a word and a person can say.
    static func isSayable(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    /// A symbol (`\p{S}`): maths, currency, a modifier or another symbol, such as ™ or an emoji.
    static func isSymbol(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: true
        default: false
        }
    }

    /// A combining mark (`\p{M}`): an accent, a point or a vowel sign.
    static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    // MARK: Machine ids, code unit by code unit

    private static let hyphen = UInt16(UInt8(ascii: "-")), underscore = UInt16(UInt8(ascii: "_")), slash = UInt16(UInt8(ascii: "/"))
    private static let plus = UInt16(UInt8(ascii: "+")), equals = UInt16(UInt8(ascii: "=")), hash = UInt16(UInt8(ascii: "#"))

    private static func isDigit(_ c: UInt16) -> Bool { (0x30...0x39).contains(c) }
    private static func isLower(_ c: UInt16) -> Bool { (0x61...0x7A).contains(c) }
    private static func isUpper(_ c: UInt16) -> Bool { (0x41...0x5A).contains(c) }
    private static func isLetter(_ c: UInt16) -> Bool { isLower(c) || isUpper(c) }
    /// `\w` written out: `[A-Za-z0-9_]`.
    private static func isWord(_ c: UInt16) -> Bool { isLetter(c) || isDigit(c) || c == underscore }
    /// `[0-9a-f]` read case-insensitively.
    private static func isHex(_ c: UInt16) -> Bool { isDigit(c) || (0x61...0x66).contains(c) || (0x41...0x46).contains(c) }
    /// A token's characters, `[A-Za-z0-9+/_-]`.
    private static func isTokenPart(_ c: UInt16) -> Bool { isWord(c) || c == plus || c == slash || c == hyphen }

    private static func string(_ units: ArraySlice<UInt16>) -> String { String(decoding: units, as: UTF16.self) }

    /// Core's `NAME_GUID`: `(?<![A-Za-z0-9_-])` 8-4-4-4-12 hex digits `(?![A-Za-z0-9_-])`, the leftmost.
    private static func firstGUID(_ u: [UInt16]) -> Range<Int>? {
        let length = 36, dashes: Set = [8, 13, 18, 23]
        guard u.count >= length else { return nil }
        let edge = { (c: UInt16) in isWord(c) || c == hyphen }
        for i in 0...(u.count - length) {
            if i > 0, edge(u[i - 1]) { continue }
            if i + length < u.count, edge(u[i + length]) { continue }
            if (0..<length).allSatisfy({ dashes.contains($0) ? u[i + $0] == hyphen : isHex(u[i + $0]) }) { return i..<(i + length) }
        }
        return nil
    }

    /// Core's `NAME_HEX`: `(?<![A-Za-z0-9_#])`, then a run of 7 or more hex digits holding a digit and a letter, with
    /// no word character after it, the leftmost.
    private static func firstHex(_ u: [UInt16]) -> Range<Int>? {
        for i in u.indices {
            if i > 0, isWord(u[i - 1]) || u[i - 1] == hash { continue }
            var end = i
            while end < u.count, isHex(u[end]) { end += 1 }
            let run = u[i..<end]
            guard run.count >= 7, end == u.count || !isWord(u[end]) else { continue }
            if run.contains(where: isDigit), run.contains(where: { !isDigit($0) }) { return i..<end }
        }
        return nil
    }

    /// Every match of core's `NAME_TOKEN`, in order, as `matchAll` finds them: `(?<![A-Za-z0-9_+/=-])`, 20 or more of
    /// `[A-Za-z0-9+/_-]`, up to two `=`, and none of those characters after it.
    private static func tokenRuns(_ u: [UInt16]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        var i = 0
        while i < u.count {
            defer { i += 1 }
            if i > 0, isTokenPart(u[i - 1]) || u[i - 1] == equals { continue }
            var end = i
            while end < u.count, isTokenPart(u[end]) { end += 1 }
            guard end - i >= 20 else { continue }
            var padded = end
            while padded < u.count, u[padded] == equals { padded += 1 }
            guard padded - end <= 2, padded == u.count || !isTokenPart(u[padded]) else { continue }
            runs.append(i..<padded)
            i = padded - 1
        }
        return runs
    }

    /// Text as JavaScript's `JSON.stringify` writes a string, as core's messages quote a name.
    static func quoted(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }
}
