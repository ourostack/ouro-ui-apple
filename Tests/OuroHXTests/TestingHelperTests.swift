import Foundation
@testable import OuroDeviceHub
import OuroHX
@testable import OuroHXTesting
import SwiftUI
import Testing

private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ouro-hx-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct DeviceHubTests {
    let elements = [
        OuroDeviceHub.Element(role: "AXButton", description: "Open", help: "", frame: .zero),
        OuroDeviceHub.Element(role: "AXButton", description: "", help: "Partially Open", frame: .zero),
        OuroDeviceHub.Element(role: "AXStaticText", description: "Closed", help: "", frame: .zero),
    ]

    @Test func pressFindsByDescriptionOrHelpExactly() {
        #expect(OuroDeviceHub.match("Open", in: elements)?.description == "Open")
        #expect(OuroDeviceHub.match("Partially Open", in: elements)?.help == "Partially Open")
        #expect(OuroDeviceHub.match("open", in: elements) == nil)
    }

    @Test func dumpListsButtonsOnly() {
        #expect(OuroDeviceHub.dumpLines(elements) == ["Open |  | 0,0 0x0", " | Partially Open | 0,0 0x0"])
    }

    @Test func exitCodesStayTheAppsOwn() {
        #expect(OuroDeviceHub.Failure.noProcess.exitCode == 1)
        #expect(OuroDeviceHub.Failure.notFound("x").exitCode == 2)
        #expect(OuroDeviceHub.Failure.notTrusted.exitCode == 3)
        #expect(OuroDeviceHub.Failure.pressFailed("x", code: -25200).exitCode == 4)
    }
}

@Suite struct DuoShotRetryTests {
    // screencapture on a CI runner exits 1 now and then, at a different shot each time (#295).
    @Test func aCaptureThatFailsOnceIsTriedAgain() {
        var calls = 0, pauses = 0
        let outcome = OuroDuoDriver.retrying(pause: { _ in pauses += 1 }) { calls += 1; return calls < 2 ? 1 : 0 }
        #expect(outcome.status == 0)
        #expect(outcome.tries == 2)
        #expect(pauses == 1)
    }

    @Test func aCaptureThatKeepsFailingGivesUpAfterItsTries() {
        var calls = 0
        let outcome = OuroDuoDriver.retrying(tries: 3, pause: { _ in }) { calls += 1; return 1 }
        #expect(outcome.status == 1)
        #expect(outcome.tries == 3)
        #expect(calls == 3)
    }

    @Test func aCommandThatCannotStartIsNotTriedAgain() {
        var calls = 0
        let outcome = OuroDuoDriver.retrying(pause: { _ in }) { calls += 1; return -1 }
        #expect(outcome.status == -1)
        #expect(calls == 1)
    }

    @Test func itWaitsItsIntervalBetweenTries() {
        var waited: [Double] = []
        _ = OuroDuoDriver.retrying(tries: 3, every: 2, pause: { waited.append($0) }) { 1 }
        #expect(waited == [2, 2])
    }

    @Test func aCaptureThatWorksAtOnceIsTriedOnce() {
        var pauses = 0
        let outcome = OuroDuoDriver.retrying(pause: { _ in pauses += 1 }) { 0 }
        #expect(outcome.tries == 1)
        #expect(pauses == 0)
    }
}

@Suite struct DuoRequestTests {
    @Test func aWaitThatOverranItsOwnLimitBlamesTheMac() {
        let stalled = OuroDuoRequests.Unanswered("Open", timeout: 90, waited: 1263).description
        #expect(stalled.hasPrefix("The Mac stalled: a 90 s wait took 1263 s. "))
        #expect(stalled.hasSuffix("did not answer \"Open\" within 90 seconds."))
        #expect(OuroDuoRequests.Unanswered("Open", timeout: 90, waited: 95).description == "The posture driver did not answer \"Open\" within 90 seconds.")
    }

    @Test func requestsAreNumberedFilesAnsweredByDoneFiles() throws {
        let dir = try scratch()
        var channel = OuroDuoRequests(directory: dir)
        let first = try channel.write("Partially Open")
        #expect(first.request.lastPathComponent == "01.request")
        #expect(first.done.lastPathComponent == "01.done")
        #expect(try String(contentsOf: first.request, encoding: .utf8) == "Partially Open")
        #expect(try channel.write("Open").request.lastPathComponent == "02.request")
        #expect(OuroDuoRequests.pending(in: dir).map(\.text) == ["Partially Open", "Open"])
        try OuroDuoRequests.answer(first, "ok")
        #expect(OuroDuoRequests.pending(in: dir).map(\.text) == ["Open"])
        #expect(try OuroDuoRequests.outcome(of: first) == "ok")
    }

    @Test func aSecondChannelNeverReusesAnAnsweredNumber() throws {
        let dir = try scratch()
        var first = OuroDuoRequests(directory: dir)
        let old = try first.write("Open")
        try OuroDuoRequests.answer(old, "ok")
        var second = OuroDuoRequests(directory: dir)
        let new = try second.write("Closed")
        #expect(new.request.lastPathComponent == "02.request")
        #expect(OuroDuoRequests.pending(in: dir).map(\.text) == ["Closed"])
    }

    @Test func theDirectoryComesFromTheEnvironment() throws {
        #expect(throws: OuroDuoRequests.MissingDirectory.self) { try OuroDuoRequests.directory(variable: "OURO_DUO_POSTURE_DIR", in: [:]) }
        #expect(try OuroDuoRequests.directory(variable: "OURO_DUO_POSTURE_DIR", in: ["OURO_DUO_POSTURE_DIR": "/tmp/duo"]).path == "/tmp/duo")
        #expect(OuroDuoRequests.defaultVariable == "OURO_DUO_POSTURE_DIR")
    }

    @MainActor @Test("A log that doesn't say who has the keys isn't read as the app having them (#795)")
    func unreadKeys() throws {
        let dir = try scratch(), variable = "OURO_DUO_TEST_UNREAD_KEYS"
        setenv(variable, dir.path, 1)
        defer { unsetenv(variable) }
        let hinge = try OuroDuoHinge(variable: variable)
        for (name, answer) in [("01", "ok"), ("02", OuroDuoDriver.keysElsewhere), ("03", "failed: the simulator's log doesn't say where the keys go")] {
            try Data(answer.utf8).write(to: dir.appendingPathComponent("\(name).done"))
        }
        #expect(try hinge.appHasKeys("app.example"))
        #expect(try !hinge.appHasKeys("app.example"))
        #expect(throws: (any Error).self) { try hinge.appHasKeys("app.example") }
    }

    /// iOS turns the app at every press but the ones in `lost`.
    @MainActor @Test("A turn iOS lost is made once more, from where it began (#924)",
                     arguments: [([], [0], true), ([1], [0, 4], true), ([1, 5], [0, 4], false)] as [(Set<Int>, [Int], Bool)])
    func lostTurn(_ lost: Set<Int>, _ tries: [Int], _ turned: Bool) {
        var presses = 0, wide = true, began: [Int] = []
        let answer = OuroDuoHinge.turn(wide: { wide }, within: 0, beforeEachTry: { began.append(presses) }) {
            presses += 1
            if !lost.contains(presses) { wide = presses.isMultiple(of: 2) }
        }
        #expect(answer == turned)
        #expect(began == tries)
        #expect(presses % 4 == 1, "the Duo ends one quarter turn on")
    }

    @Test("The log's last route says whether the app gets the keys after a fold (#460)")
    func keysRoute() {
        let toApp = """
            backboardd[1790:14747] chain did update (setDeferringRules) <<keyboardFocus>; selectionPath: primary; finalStringTargetIndex: 1> [
                <token: com.apple.frontboard.systemappservices/SSK.primary.root(mainDisplay):SB-main; pid: 1768>,
                <token: com.apple.frontboard.systemappservices/FBSceneManager:sceneID%3Abot.ouro.hx.gallery-default; pid: 27518>
            ]

            """
        let toSpringBoard = """
            backboardd[1790:14747] chain did update (setDeferringRules) <<keyboardFocus>; selectionPath: primary; finalStringTargetIndex: 0> [
                <token: com.apple.frontboard.systemappservices/SSK.primary.root(mainDisplay):SB-main; pid: 1768>
            ]

            """
        #expect(OuroDuoDriver.keysReach("bot.ouro.hx.gallery", log: toSpringBoard + toApp) == true)
        #expect(OuroDuoDriver.keysReach("bot.ouro.hx.gallery", log: toApp + toSpringBoard) == false)
        #expect(OuroDuoDriver.keysReach("bot.ouro.hx", log: toApp) == false, "another app whose ID starts the same")
        #expect(OuroDuoDriver.keysReach("bot.ouro.hx.gallery", log: "Timestamp") == nil)
        let cutShort = String(toSpringBoard[..<toSpringBoard.range(of: "pid: 1768")!.lowerBound])
        #expect(OuroDuoDriver.keysReach("bot.ouro.hx.gallery", log: toApp + cutShort) == nil, "a route the log cuts short says nothing")
    }

    @Test func theDriverPressesPosturesAndRefusesTheRest() throws {
        let dir = try scratch()
        var channel = OuroDuoRequests(directory: dir)
        let open = try channel.write("Open")
        let odd = try channel.write("Rotate Left") // Device Hub has no such button (#213).
        var pressed: [String] = []
        var said: [String] = []
        let handled = OuroDuoDriver.handlePending(in: dir, log: { said.append($0) }) { pressed.append($0); return true }
        #expect(handled == 2)
        #expect(pressed == ["Open"])
        #expect(try OuroDuoRequests.outcome(of: open) == "ok")
        #expect(try OuroDuoRequests.outcome(of: odd).hasPrefix("unsupported"))
        #expect(said.prefix(3) == ["01 \"Open\" taken up", "01 \"Open\" answered: ok", "02 \"Rotate Left\" taken up"])
    }

    /// Each element read is a question a starved Mac answers slowly, so the search stops at the button (#531).
    @Test func theDriverReadsNoFurtherThanTheButtonItWants() {
        let tree = [0: [1, 4], 1: [2, 3], 4: [5, 6]]
        let search = { (wanted: Int) in OuroDeviceHub.first(from: 0, children: { tree[$0] ?? [] }, matches: { $0 == wanted }) }
        #expect(search(2) == (2, 3))
        #expect(search(4) == (4, 5))
        #expect(search(9) == (nil, 7))
    }
}

@Suite @MainActor struct SnapshotTests {
    @Test func aSnapshotRecordsThenMatchesThenSpotsADifference() throws {
        let dir = try scratch()
        let swatch = { (color: Color) in color.frame(width: 20, height: 20) }
        #expect(try OuroSnapshot.verify(swatch(.red), named: "swatch", in: dir) == .recorded)
        #expect(try OuroSnapshot.verify(swatch(.red), named: "swatch", in: dir) == .matched)
        guard case let .differs(fraction) = try OuroSnapshot.verify(swatch(.blue), named: "swatch", in: dir) else {
            Issue.record("expected a difference"); return
        }
        #expect(fraction == 1)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("swatch.actual.png").path))
    }

    /// Siri shows custom SwiftUI snippets; an HX view must render in every mode it can be shown in.
    @Test(arguments: [OuroSnapshot.Appearance.light, .dark, .increasedContrast])
    func aThemedSnippetRendersInEveryMode(appearance: OuroSnapshot.Appearance) throws {
        let snippet = SnippetProbe().ouroTheme(.pearl)
        let image = try #require(OuroSnapshot.render(snippet, size: CGSize(width: 320, height: 120), appearance: appearance))
        #expect(image.width == 320 * Int(OuroSnapshot.scale))
        let expected = OuroHXStyle(theme: OuroTokens.pearl, scheme: appearance.scheme, contrast: appearance.contrast).colors.card
        let pixel = try #require(OuroSnapshot.pixel(of: image, x: 8, y: image.height / 2))
        #expect(OuroColor.contrastRatio(pixel, expected.resolve(in: EnvironmentValues())) < 1.05)
    }
}

private struct SnippetProbe: View {
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTheme) private var theme
    var body: some View {
        RoundedRectangle(cornerRadius: theme.radius(.xl)).fill(colors.card)
            .overlay(Text("Added milk").foregroundStyle(colors.cardForeground))
    }
}
