import OuroFeelCore
import Testing

/// What you're typing survives a new shape (#694).
struct FeelTypingTests {
    private func read(before: String = "24168", caret: Int? = 3, fields: [FeelTypingField]? = nil, after: String? = "241368",
                      quit: Bool = false, shapeChanged: Bool = true, anotherField: Bool = false,
                      keys: FeelTypingKeys = .notAsked) -> FeelResult {
        FeelTyping.judge([FeelTypingRead(change: "opening the Duo", before: before, caret: caret, quit: quit, shapeChanged: shapeChanged,
                                         fields: fields ?? [FeelTypingField(words: before, hasCaret: true)],
                                         inAnotherField: anotherField, typed: "3", after: after, keys: keys)])
    }

    @Test func keepingTheWordsAndTheCaretPasses() {
        #expect(read().passed)
        #expect(read(before: "", caret: nil, after: nil).passed)
        #expect(read(before: "", caret: 0, after: "3").passed)
    }

    @Test func eachLossIsNamed() {
        let losses: [(FeelResult, String)] = [
            (read(quit: true), "made the app quit"),
            (read(before: "", caret: nil, quit: true), "an empty field made the app quit"),
            (read(fields: [FeelTypingField(words: "", hasCaret: true)]), "lost the words: 5 characters before, 0 after"),
            (read(fields: [FeelTypingField(words: "24168", hasCaret: false)]), "lost the caret"),
            (read(fields: [FeelTypingField(words: "24168", hasCaret: false), FeelTypingField(words: "", hasCaret: true)]), "to another field"),
            (read(before: "", caret: nil, anotherField: true), "to another field"),
            (read(after: nil), "lost the caret as typing went on"),
            (read(fields: []), "took the field away"),
            (read(after: "241683"), "moved the caret from 3 characters in to 5"),
            (read(after: "3"), "changed the words"),
            (read(after: "24168", keys: .app), "takes no typing"),
            (read(before: "", caret: 0, after: "", keys: .app), "an empty field left a caret that takes no typing"),
        ]
        for (result, words) in losses {
            #expect(result.detections.count == 1 && result.detections[0].what.contains(words), "\(result.text)")
        }
    }

    @Test func aCaretWhosePlaceIsUnknownIsJudgedOnlyByWhetherItTakesTyping() {
        #expect(read(caret: nil, after: "324168").passed)
        #expect(read(caret: nil, after: "24168", keys: .app).detections.count == 1)
        let kept = read(caret: nil, after: "24168", keys: .iOS)
        #expect(!kept.passed && kept.detections.isEmpty, "\(kept.text)")
    }

    @Test func wordsAndCaretLostTogetherAreBothSaid() {
        #expect(read(fields: [FeelTypingField(words: "", hasCaret: false)]).detections.count == 2)
    }

    @Test func whatIOSDidOrNobodySawIsNeitherAPassNorABug() {
        let unseen = [
            read(shapeChanged: false),
            read(fields: [FeelTypingField(words: "24168", hasCaret: false)], keys: .iOS),
            read(after: "24168", keys: .iOS),
            read(before: "", caret: 0, after: "", keys: .iOS),
            read(fields: [FeelTypingField(words: "24168", hasCaret: false)], keys: .unknown),
            read(after: "24168", keys: .unknown),
            FeelTyping.judge([]),
            FeelTyping.judge([], problems: ["the field never took the caret"]),
        ]
        for result in unseen {
            #expect(!result.passed && result.detections.isEmpty && result.summary.hasPrefix("could not check"), "\(result.text)")
        }
        // Words the app lost are its own doing, wherever the keys went.
        #expect(read(fields: [FeelTypingField(words: "", hasCaret: false)], keys: .iOS).detections.count == 1)
    }

    /// `testTypingSurvivesTheFold` has another go on the words "iOS kept the keys", so only a first text iOS is known to have
    /// kept may say them (#797).
    @Test func aFirstTextThatNeverShowedNamesIOSOnlyWhenIOSHadTheKeys() {
        func namesIOS(before: String? = "", after: String?, _ appHasKeys: (() -> Bool?)?) -> Bool {
            let result = FeelTyping.judge([], problems: [FeelTyping.neverShowed(before: before, after: after, appHasKeys: appHasKeys)])
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
            return result.findings.contains { $0.what.contains("iOS kept the keys") }
        }
        #expect(namesIOS(after: "") { false })
        #expect(namesIOS(after: nil) { false })
        #expect(namesIOS(before: nil, after: "") { false })
        #expect(!namesIOS(after: "") { true })
        #expect(!namesIOS(after: "") { nil })
        #expect(!namesIOS(after: "", nil))
        // Some of it showed, so the keys reached the app.
        #expect(!namesIOS(after: "24") { false })
    }

    @Test func aCaretAtTheEndPassesAndSaysWhatItCannotShow() {
        let result = read(caret: 5, after: "241683")
        #expect(result.passed && result.summary.contains("the caret at their end") && result.text.contains("would not show"), "\(result.text)")
        #expect(!read().text.contains("at their end"))
    }

    @Test func aReportNeverCarriesTheWords() {
        #expect(!read(before: "salt", fields: [FeelTypingField(words: "sal", hasCaret: true)]).text.contains("sal"))
    }
}
