import Foundation
import OuroApp
@testable import OuroAppExample
import Testing

/// What the shopping list does when it's told to start again before a change is saved.
@Suite struct ListBrainTests {
    private let brain = ListBrain()

    @Test func anItemWhoseSaveFailedIsStillThereAfterANewStart() async {
        await open(with: [String]())
        await answer(await send("add", "add", ["name": "Milk"]), .failed(.refused))

        // Another copy of the app has added its own milk.
        let reply = await open(with: ["Milk"])
        #expect(names(in: reply) == ["Milk", "Milk"])
        #expect(saved(in: reply)?.map(\.name) == ["Milk", "Milk"])
        await answer(reply, .ok(.null))
        #expect(await open(with: saved(in: reply) ?? []).jobs.isEmpty)
    }

    @Test func aSaveThatLandedUnheardIsNotAddedTwice() async {
        await open(with: [String]())
        let landed = saved(in: await send("add", "add", ["name": "Milk"])) ?? []
        #expect(names(in: await open(with: landed)) == ["Milk"])
    }

    @Test func onlyTheItemAPersonDeletedStaysDeleted() async throws {
        await open(with: [String]())
        let landed = try #require(saved(in: await send("add", "add", ["name": "Milk"])))
        _ = await send(landed[0].id, "delete")
        await answer(await send("question", "confirm"), .failed(.refused))
        let reply = await open(with: landed + [Item(id: "another", name: "Milk")])
        #expect(saved(in: reply) == [Item(id: "another", name: "Milk")])
    }

    @Test func aChangeAnEarlierSaveHoldsIsNotPutBack() async throws {
        await open(with: [String]())
        let milk = await send("add", "add", ["name": "Milk"])
        let bread = await send("add", "add", ["name": "Bread"])
        await answer(milk, .ok(.null))
        await answer(bread, .failed(.refused))
        // Another copy has deleted the milk since.
        #expect(names(in: await open(with: [String]())) == ["Bread"])
    }

    @Test func theWarningGoesOnceEverythingIsSaved() async {
        await open(with: [String]())
        await answer(await send("add", "add", ["name": "Milk"]), .failed(.refused))
        let first = await send("not-saved", "retry")
        let second = await send("not-saved", "retry")
        #expect(second.tree?.children.contains { $0.id == "not-saved" } == true)
        await answer(first, .ok(.null))
        await answer(second, .failed(.refused))
        let reply = await send("add", "keep")
        #expect(reply.tree?.children.contains { $0.id == "not-saved" } == false)
    }

    @Test func aPressBeforeTheListIsReadAgainCounts() async {
        await open(with: [String]())
        _ = await brain.reply(to: start())
        _ = await send("add", "add", ["name": "Milk"])
        // The second start comes before the first one's read has answered.
        let reply = await open(with: ["Eggs"])
        #expect(names(in: reply) == ["Eggs", "Milk"])
        #expect(saved(in: reply)?.map(\.name) == ["Eggs", "Milk"])
    }

    @Test func aListThatCannotBeReadKeepsWhatIsNotSavedAndSaysSo() async {
        _ = await brain.reply(to: start())
        _ = await send("add", "add", ["name": "Milk"])
        let reply = await brain.reply(to: OuroAppMessage(now: 0, .answer(id: "read", .failed(.locked))))
        #expect(reply.jobs.isEmpty)
        #expect(reply.tree?.props["mayLose"] == .bool(true))
        #expect(names(in: await open(with: ["Eggs"])) == ["Eggs", "Milk"])
    }

    private struct Item: Equatable { var id: String, name: String }

    /// Every start has bytes of its own, as the host's do.
    private func start() -> OuroAppMessage {
        OuroAppMessage(now: 0, .start(.init(capabilities: [], seed: Data((0..<32).map { _ in UInt8.random(in: 0...255) }), device: .init(
            timeZone: .init(name: "Europe/Oslo", from: 0, until: 1, offsetSeconds: 3600, transitions: []), firstDayOfWeek: 1, language: "nb-NO", isOnline: true, textSize: 1, reducedMotion: false))))
    }

    /// Starts the list, and answers its read with these names under another copy's ids.
    @discardableResult private func open(with names: [String]) async -> OuroAppReply {
        await open(with: names.map { Item(id: "another-\($0)", name: $0) })
    }

    @discardableResult private func open(with items: [Item]) async -> OuroAppReply {
        _ = await brain.reply(to: start())
        let list: OuroAppValue = ["items": .array(items.map { ["id": .string($0.id), "name": .string($0.name)] })]
        let answer = (try? list.json()).map { OuroAppAnswer.ok(.bytes($0)) } ?? .failed(.damaged)
        return await brain.reply(to: OuroAppMessage(now: 0, .answer(id: "read", answer)))
    }

    private func send(_ id: String, _ name: String, _ value: [String: OuroAppValue]? = nil) async -> OuroAppReply {
        await brain.reply(to: OuroAppMessage(now: 0, .event(OuroAppEvent(id: id, name, value: value))))
    }

    private func answer(_ reply: OuroAppReply, _ answer: OuroAppAnswer) async {
        #expect(!reply.jobs.isEmpty)
        for job in reply.jobs { _ = await brain.reply(to: OuroAppMessage(now: 0, .answer(id: job.id, answer))) }
    }

    private func names(in reply: OuroAppReply) -> [String] {
        reply.tree?.children.filter { $0.component == "App.Item" }.compactMap { $0.props["name"]?.string } ?? []
    }

    /// The items in the last save the reply asks for.
    private func saved(in reply: OuroAppReply) -> [Item]? {
        guard case .fileWrite(_, let data)? = reply.jobs.last?.work else { return nil }
        return (try? OuroAppValue(json: data))?["items"]?.array?.compactMap { item in
            guard let id = item["id"]?.string, let name = item["name"]?.string else { return nil }
            return Item(id: id, name: name)
        }
    }
}
