import Foundation
public import OuroReins

/// The board for an agent: what a person reads on it, and what they can press.
extension Ideas: ReinsDrivable {
    struct Written: ReinsInput { let words: String }
    struct Chosen: ReinsInput { let id: String }
    struct Wanting: ReinsInput { let id: String; let on: Bool }
    struct Reworded: ReinsInput { let id: String; let words: String }

    public var reinsNode: ReinsNode {
        ReinsNode("ideas", state: reinsState, actions: reinsActions)
    }

    private var reinsState: ReinsValue {
        var state: [String: ReinsValue] = [
            "open": .bool(isOpen),
            "yours": .array(yours.map(reinsValue)),
            "beforeSend": .string(beforeSend),
        ]
        if parts.contains(.board) { state["others"] = .array(others.map(reinsValue)) }
        if let news { state["news"] = .string(news) }
        if let problem = problem ?? (didNotLoad ? IdeasText.didNotLoad : nil) { state["problem"] = .string(problem) }
        return .object(state)
    }

    private func reinsValue(_ mine: IdeasMine) -> ReinsValue {
        var value: [String: ReinsValue] = ["id": .string(mine.id), "words": .string(mine.words), "state": .string(mine.state.rawValue)]
        value["answer"] = mine.answer.map(ReinsValue.string)
        value["line"] = line(mine.line, mine.drawing).map(ReinsValue.string)
        value["drawing"] = drawing(mine.drawing).map { .string($0.says) }
        return .object(value)
    }

    private func reinsValue(_ other: IdeasOther) -> ReinsValue {
        var value: [String: ReinsValue] = ["id": .string(other.id), "place": .string(other.place.rawValue), "wanted": .bool(other.wanted)]
        value["words"] = other.words.map(ReinsValue.string)
        value["answer"] = other.answer.map(ReinsValue.string)
        value["line"] = line(other.line, other.drawing).map(ReinsValue.string)
        value["drawing"] = drawing(other.drawing).map { .string($0.says) }
        value["says"] = IdeasText.wanted(other).map(ReinsValue.string)
        return .object(value)
    }

    private var reinsActions: [ReinsAction] {
        var actions: [ReinsAction] = []
        if isOpen {
            actions.append(ReinsAction("send", "Send an idea, in the person's own words", input: Written.self) { [unowned self] in
                try await self.sendApart(try self.written($0.words))
            })
        }
        if others.contains(where: \.canWant) {
            actions.append(ReinsAction("want", "I want this, or not any more", input: Wanting.self) { [unowned self] input in
                try self.known(self.others.contains { $0.id == input.id && $0.canWant }, input.id)
                await self.want(input.id, input.on)
                try self.wentThrough(.idea(input.id))
            })
        }
        if others.contains(where: \.canReport) {
            actions.append(ReinsAction("report", "Report this", input: Chosen.self) { [unowned self] input in
                try self.known(self.others.contains { $0.id == input.id && $0.canReport }, input.id)
                await self.report(input.id)
                try self.wentThrough(.idea(input.id))
            })
        }
        if yours.contains(where: { $0.state == .asked }) {
            actions.append(ReinsAction("yes", "Yes, that!", input: Chosen.self) { [unowned self] input in
                try self.known(self.yours.contains { $0.id == input.id && $0.state == .asked }, input.id)
                await self.yes(input.id)
                try self.wentThrough(.idea(input.id))
            })
        }
        if yours.contains(where: \.canChange) {
            actions.append(ReinsAction("changeWords", "Change my words, which replaces what was sent", input: Reworded.self) { [unowned self] input in
                try self.known(self.yours.contains { $0.id == input.id && $0.canChange }, input.id)
                guard self.screen != .rewording(input.id) else {
                    throw IdeasReinsError(description: "The person is changing those words themselves.")
                }
                try await self.changeApart(input.id, try self.written(input.words))
            })
        }
        if yours.contains(where: { $0.state != .in }) {
            actions.append(ReinsAction("takeDown", "Take it down", input: Chosen.self) { [unowned self] input in
                try self.known(self.yours.contains { $0.id == input.id && $0.state != .in }, input.id)
                await self.takeDown(input.id)
                try self.wentThrough(.idea(input.id))
            })
        }
        if hasSomethingToTakeBack {
            actions.append(ReinsAction("takeAllBack", "Take back my ideas: deletes everything they sent and wanted") { [unowned self] in
                await self.takeAllBack()
                try self.wentThrough(.takeAllBack)
            })
        }
        if yours.contains(where: { canShow($0.id) }) || others.contains(where: { canShow($0.id) }) {
            actions.append(ReinsAction("show", "Show me where it is in the app", input: Chosen.self) { [unowned self] input in
                try self.known(self.canShow(input.id), input.id)
                await self.show(input.id)
            })
        }
        return actions
    }

    private func known(_ found: Bool, _ id: String) throws {
        guard !isTakingBack else { throw IdeasReinsError.isTakingBack }
        guard found else { throw IdeasReinsError(description: "That doesn't work for \(id). Read ls again for the ideas it works for.") }
        guard !busy.contains(id) else { throw IdeasReinsError(description: "Something is still going through for \(id). Try again when it's done.") }
    }

    private func wentThrough(_ kind: Failure) throws {
        if let problem = problem(of: kind) { throw IdeasReinsError(description: problem) }
    }

    private func written(_ text: String) throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw IdeasReinsError(description: "There are no words to send.") }
        return text
    }
}

struct IdeasReinsError: Error, CustomStringConvertible {
    let description: String

    static let isTakingBack = IdeasReinsError(description: "Their ideas are being taken back. Try again when that's done.")
}
