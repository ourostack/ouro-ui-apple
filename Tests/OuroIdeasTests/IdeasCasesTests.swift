import Foundation
import Testing
@testable import OuroIdeas

/// Core's `ideas.cases.json`: how a page is read, and what the board says and shows for it.
@MainActor @Suite struct IdeasCasesTests {
    /// Cases core still has to change, by what they're about. One fails here the day it passes.
    static let pending = [
        "a question comes first, with its drawing": "One they've already read stands behind other news here, or \"Not now\" would hide every later answer.",
    ]

    private struct File: Decodable {
        let words: [String: String]
    }

    private static func file() throws -> Data {
        try Data(contentsOf: #require(Bundle.module.url(forResource: "ideas.cases", withExtension: "json")))
    }

    @Test func everyCaseComesOutAsCoreSays() async throws {
        let file = try #require(JSONSerialization.jsonObject(with: Self.file()) as? [String: Any])
        let cases = try #require(file["cases"] as? [[String: Any]])
        #expect(cases.count >= 70)
        for one in cases {
            let why = try #require(one["why"] as? String), what = try #require(one["do"] as? String)
            let given = try #require(one["with"] as? [String: Any]), expected = try #require(one["expect"] as? [String: Any])
            let got = try await run(what, given)
            let matches = NSDictionary(dictionary: got).isEqual(to: expected)
            #expect(matches == (Self.pending[why] == nil), "\(why): \(got) where core says \(expected)")
        }
    }

    @Test func everyFixedLineIsCores() throws {
        let words = try JSONDecoder().decode(File.self, from: Self.file()).words
        func core(_ name: String) throws -> String { try #require(words[name]) }
        #expect(IdeasText.didNotLoad == (try core("didNotLoad")))
        #expect(IdeasText.problem(.send) == (try core("didNotSend")))
        #expect(IdeasText.problem(.takeAllBack) == (try core("didNotGoThrough")))
        #expect(IdeasText.reads(IdeasOther(id: "a", words: nil)) == (try core("anIdea")))
        #expect(IdeasWords(app: "", questions: [], readBy: []).sent == (try core("sent")))
    }

    private func run(_ what: String, _ given: [String: Any]) async throws -> [String: Any] {
        switch what {
        case "read":
            guard let page = try? read(IdeasPage.self, given["page"]) else { return ["refused": true] }
            return [
                "open": page.open, "yours": page.yours.map(fields), "others": page.others.map(fields),
                "new": page.new.map { ["id": $0.id, "spot": $0.spot, "name": $0.name] } ?? NSNull(), "readBy": page.readBy ?? NSNull(),
            ]
        case "before-send":
            let words = IdeasWords(app: "", questions: [], readBy: [], whoSees: given["whoSees"] as? String)
            return ["says": words.beforeSend(board: try #require(given["board"] as? Bool), readBy: try #require(given["readBy"] as? [String]))]
        case "came-back":
            return ["says": IdeasText.back(try read(IdeasMine.self, given["idea"]), sent: given["sent"] as? String) ?? NSNull()]
        case "status":
            return ["says": IdeasText.status(try read(IdeasOther.self, given["idea"])) ?? NSNull()]
        case "name":
            // A case gives only the fields a name is made of.
            var idea = try #require(given["idea"] as? [String: Any])
            idea["id"] = "o"
            idea["place"] = "idea"
            return ["says": IdeasText.name(try #require(given["title"] as? String), try read(IdeasOther.self, idea))]
        case "news":
            let ideas = await board(Service(try read(IdeasPage.self, given["page"])),
                                    parts: given["drawings"] as? Bool == false ? IdeasParts.all.subtracting(.drawings) : .all)
            return ["says": ideas.news ?? NSNull(), "asked": ideas.asked?.id ?? NSNull(),
                    "arrived": (ideas.asked == nil ? ideas.arrived?.id : nil) ?? NSNull()]
        case "sections":
            let page = try read(IdeasPage.self, given["page"])
            let shown = IdeasSections(yours: page.yours, others: page.others).showing(given["draft"] as? String ?? "")
            return ["waiting": shown.waiting.map(\.id), "arrived": shown.arrived.map(\.id), "new": shown.new.map(\.id),
                    "building": shown.building.map(\.id), "ideas": shown.ideas.map(\.id), "cut": shown.isCut]
        default:
            Issue.record("no such thing to work out: \(what)")
            return [:]
        }
    }

    private func read<Value: Decodable>(_ type: Value.Type, _ json: Any?) throws -> Value {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: #require(json), options: .fragmentsAllowed))
    }

    private func fields(_ mine: IdeasMine) -> [String: Any] {
        ["id": mine.id, "words": mine.words, "state": mine.state.rawValue, "given": mine.stateAsSent, "answer": mine.answer ?? NSNull(),
         "line": mine.line ?? NSNull(), "drawing": fields(mine.drawing), "spot": mine.spot ?? NSNull(), "unseen": mine.unseen,
         "update": mine.update, "canChange": mine.canChange]
    }

    private func fields(_ other: IdeasOther) -> [String: Any] {
        ["id": other.id, "words": other.words ?? NSNull(), "place": other.place.rawValue, "answer": other.answer ?? NSNull(),
         "line": other.line ?? NSNull(), "drawing": fields(other.drawing), "wanted": other.wanted, "count": other.count ?? NSNull(),
         "canReport": other.canReport, "spot": other.spot ?? NSNull(), "unseen": other.unseen, "update": other.update]
    }

    private func fields(_ drawing: IdeasDrawing?) -> Any {
        guard let drawing else { return NSNull() }
        return ["screen": drawing.screen, "alone": drawing.alone ?? NSNull(), "says": drawing.says] as [String: Any]
    }
}
