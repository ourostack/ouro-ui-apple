import Foundation
import Testing
@testable import OuroIdeas

private actor SeenCalls {
    var ids: [[String]] = []
    var states: [[IdeasSeen]] = []

    func record(_ ids: [String]) { self.ids.append(ids) }
    func record(_ states: [IdeasSeen]) { self.states.append(states) }
}

@Suite struct IdeasStoreCompatibilityTests {
    @Test func releasedInitializerAndMutableSeenStillReceiveIDs() async throws {
        let service = Service(IdeasPage())
        let original = service.store
        let first = SeenCalls()
        let second = SeenCalls()
        var store = IdeasStore(
            load: original.load, send: original.send, yes: original.yes, changeWords: original.changeWords,
            takeDown: original.takeDown, takeAllBack: original.takeAllBack, want: original.want, report: original.report,
            seen: { await first.record($0) }, picture: original.picture
        )
        let copy = store
        try await store.seen(["direct"])
        try await store.saw([IdeasSeen(id: "one", state: "kept"), IdeasSeen(id: "two", state: "in")])
        store.seen = { await second.record($0) }
        try await store.saw([IdeasSeen(id: "three", state: "yes")])
        try await copy.saw([IdeasSeen(id: "four", state: "asked")])
        #expect(await first.ids == [["direct"], ["one", "two"], ["four"]])
        #expect(await second.ids == [["three"]])
    }

    @Test func stateAwareStoresKeepStatesAndRefuseIDOnlyCalls() async throws {
        let service = Service(IdeasPage())
        var store = service.store
        let calls = SeenCalls()
        store.saw = { await calls.record($0) }
        let seen = [IdeasSeen(id: "one", state: "kept"), IdeasSeen(id: "two", state: "deciding")]
        try await store.saw(seen)
        #expect(await calls.states == [seen])
        do {
            try await store.seen(["one"])
            Issue.record("An ID-only call cannot identify the state that was seen")
        } catch is IdeasRefusal {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func legacyAdapterPropagatesErrors() async throws {
        let original = Service(IdeasPage()).store
        let store = IdeasStore(
            load: original.load, send: original.send, yes: original.yes, changeWords: original.changeWords,
            takeDown: original.takeDown, takeAllBack: original.takeAllBack, want: original.want, report: original.report,
            seen: { _ in throw IdeasRefusal("No") }, picture: original.picture
        )
        do {
            try await store.saw([IdeasSeen(id: "one", state: "in")])
            Issue.record("The legacy handler's error should be propagated")
        } catch let refusal as IdeasRefusal {
            #expect(refusal.says == "No")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
