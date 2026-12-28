import OuroFeelCore
import Testing

/// What you're typing survives a new shape (#694).
struct FeelTypingTests {
    private func read(before: String = "24168", caret: Int? = 3, fields: [FeelTypingField]? = nil, after: String? = "241368",
                      quit: Bool = false, shapeChanged: Bool = true, appHasKeys: Bool? = nil) -> FeelResult {
        FeelTyping.judge([FeelTypingRead(change: "opening the Duo", before: before, caret: caret, quit: quit, shapeChanged: shapeChanged,
                                         fields: fields ?? [FeelTypingField(words: before, hasCaret: true)], typed: "3", after: after,
                                         appHasKeys: appHasKeys)])
    }

    @Test func keepingTheWordsAndTheCaretPasses() {
        #expect(read().passed)
        #expect(read(before: "", caret: nil, after: nil).passed)
    }

    @Test func eachLossIsNamed() {
        let losses: [(FeelResult, String)] = [
            (read(quit: true), "made the app quit"),
            (read(before: "", caret: nil, quit: true), "an empty field made the app quit"),
            (read(fields: [FeelTypingField(words: "", hasCaret: true)]), "lost the words: 5 characters before, 0 after"),
            (read(fields: [FeelTypingField(words: "24168", hasCaret: false)]), "lost the caret"),
            (read(fields: [FeelTypingField(words: "24168", hasCaret: false), FeelTypingField(words: "", hasCaret: true)]), "to another field"),
            (read(fields: []), "took the field away"),
            (read(after: "241683"), "moved the caret from 3 characters in to 5"),
            (read(after: "3"), "changed the words"),
            (read(after: "24168", appHasKeys: true), "takes no typing"),
        ]
        for (result, words) in losses {
            #expect(result.detections.count == 1 && result.detections[0].what.contains(words), "\(result.text)")
        }
    }

    @Test func wordsAndCaretLostTogetherAreBothSaid() {
        #expect(read(fields: [FeelTypingField(words: "", hasCaret: false)]).detections.count == 2)
    }

    @Test func whatIOSDidOrNobodySawIsNeitherAPassNorABug() {
        let unseen = [
            read(shapeChanged: false),
            read(fields: [FeelTypingField(words: "24168", hasCaret: false)], appHasKeys: false),
            read(after: "24168", appHasKeys: false),
            read(after: "24168"),
            FeelTyping.judge([]),
            FeelTyping.judge([], problems: ["the field never took the caret"]),
        ]
        for result in unseen {
            #expect(!result.passed && result.detections.isEmpty && result.summary.hasPrefix("could not check"), "\(result.text)")
        }
        // Words the app lost are its own doing, wherever the keys went.
        #expect(read(fields: [FeelTypingField(words: "", hasCaret: false)], appHasKeys: false).detections.count == 1)
    }

    @Test func aReportNeverCarriesTheWords() {
        #expect(!read(before: "salt", fields: [FeelTypingField(words: "sal", hasCaret: true)]).text.contains("sal"))
    }
}
