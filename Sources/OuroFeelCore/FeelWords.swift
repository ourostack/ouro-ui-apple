import Foundation

/// Words are for people, under the content is the canvas: no text on screen is a value the program meant for itself.
///
/// The web's half is Ouro check's `leaked-value`. This reads what a Swift app leaks: an error by its own name, a
/// bridged error's description, an optional printed whole, and a placeholder left unfilled. A link in a line of text is read
/// for its address too, which iOS gives as its identifier: with a placeholder in it, a tap does nothing (#525).
public enum FeelWords {
    /// What a leak is called, and how it reads. An error's name counts alone or before what it says, so a sentence that
    /// names one passes.
    static let leaks: [(kind: String, pattern: String)] = [
        ("an error's own name", #"(^|[:(] ?)([A-Z][A-Za-z0-9_]*\.)*([A-Z][a-z]+)+(Error|Exception)(?=[:(]|\.?$)"#),
        ("an error's domain and code", #"\bError Domain=|\([A-Za-z0-9_.]+ error -?[0-9]+\.\)"#),
        ("an optional printed whole", #"\bOptional\("#),
        ("an object's address", #"<[A-Za-z_][A-Za-z0-9_.]*: 0x[0-9a-f]+>"#),
        ("a placeholder nothing filled in", placeholder),
    ]

    /// `%@`, `%lld` or `%.2f`, as written or as an address escapes it (`%25@`). Not a percentage run into the next word:
    /// `100%lustig`, or `100%25luxury` in an address.
    static let placeholder = #"(?<![0-9])%(25)?([0-9]+\$)?(@|((ll?)?[duf]|\.[0-9]+f)(?![A-Za-z0-9'’]))"#

    /// The kind of leak in a line of text, and nil for words meant for a person.
    public static func leak(in text: String) -> String? {
        leaks.first { text.range(of: $0.pattern, options: .regularExpression) != nil }?.kind
    }

    public static func check(_ words: [String]) -> FeelResult { check(words, links: []) }

    package static func check(_ words: [String], links: [(label: String, address: String)]) -> FeelResult {
        var findings = words.compactMap { word in
            leak(in: word).map { FeelFinding(what: "\"\(word.prefix(80))\" shows \($0)") }
        }
        findings += links.filter { $0.address.range(of: placeholder, options: .regularExpression) != nil }.map {
            FeelFinding(what: "the link \"\($0.label.prefix(80))\" goes nowhere: its address is \"\($0.address.prefix(80))\", a placeholder nothing filled in")
        }
        if words.isEmpty { findings.append(.couldNotCheck("no words were on screen")) }
        return FeelResult.judged(check: FeelCheck.wordsAreForPeople.name,
                                 passing: "all \(words.count) pieces of text are words for a person",
                                 failing: { "\($0 == 1 ? "1 piece of text holds" : "\($0) pieces of text hold") a value the program meant for itself" },
                                 measures: ["words": Double(words.count)], findings: findings)
    }
}
