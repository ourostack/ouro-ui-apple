import CoreGraphics
@testable import OuroHX
import Testing

@Suite struct UpdateSurfaceTests {
    @Test func stateNamesAndSentencesMatchWeb() {
        #expect(OuroUpdateState.allCases.map(\.rawValue) == [
            "notChecked", "checking", "current", "updateAvailable", "installing",
            "readyToRelaunch", "installed", "unavailable", "failed",
        ])
        let lines = OuroUpdateState.allCases.map { $0.statusLine(appName: "Example", version: "1.4") }
        #expect(lines == [
            "Updates have not been checked yet.", "Checking for updates…", "Example is up to date.",
            "Update 1.4 is available.", "Installing update…", "Update 1.4 is downloaded and ready to install.",
            "Updated to 1.4 on this launch.", "Updates are unavailable.", "The update check or install failed.",
        ])
    }

    @Test func failureNamesThePreviousWork() {
        #expect(OuroUpdateState.failed.statusLine(before: .checking, appName: "Example") == "Couldn't check for updates.")
        for before in [OuroUpdateState.installing, .readyToRelaunch] {
            #expect(OuroUpdateState.failed.statusLine(before: before, appName: "Example", version: "1.4") == "Update 1.4 failed.")
            #expect(OuroUpdateState.failed.statusLine(before: before, appName: "Example") == "The update failed.")
        }
        #expect(OuroUpdateState.failed.statusLine(before: .updateAvailable, appName: "Example") == "The update check or install failed.")
    }

    @Test func onlyAChangedStateIsAnnounced() {
        for state in OuroUpdateState.allCases {
            #expect(state.announcement(from: state, appName: "Example") == nil)
        }
        #expect(OuroUpdateState.failed.announcement(from: .checking, appName: "Example") == "Couldn't check for updates.")
        #expect(OuroUpdateState.installed.announcement(from: .readyToRelaunch, appName: "Example") == nil)
    }

    @MainActor @Test func anAgentDoesWhatTheStateAllows() {
        let expected: [OuroUpdateState: [OuroUpdateAction]] = [
            .notChecked: [.check, .goBack], .checking: [.goBack], .current: [.check, .goBack],
            .updateAvailable: [.download, .goBack], .installing: [], .readyToRelaunch: [.relaunch, .goBack],
            .installed: [.check, .goBack], .unavailable: [.goBack], .failed: [.check, .goBack],
        ]
        for state in OuroUpdateState.allCases {
            var ran: [OuroUpdateAction] = []
            let agent = OuroUpdateAgent(
                update: OuroUpdateSnapshot(state: state, current: "1.3", version: "1.4", back: "1.2"),
                onCheck: { ran.append(.check) }, onDownload: { ran.append(.download) },
                onRelaunch: { ran.append(.relaunch) }, onGoBack: { ran.append(.goBack) }
            )
            #expect(agent.actions == expected[state], "\(state)")
            for action in OuroUpdateAction.allCases {
                #expect(agent.perform(action) == (expected[state]?.contains(action) == true), "\(state) \(action)")
            }
            #expect(ran == expected[state], "\(state)")
        }
    }

    @MainActor @Test func anAgentIsNotOfferedWhatTheAppLeftOut() {
        let agent = OuroUpdateAgent(update: .init(state: .readyToRelaunch, back: "1.2"), onCheck: {}, onGoBack: {})
        #expect(agent.actions == [.goBack])
        #expect(!agent.perform(.relaunch))
        #expect(OuroUpdateSnapshot(state: .current).actions == [.check])
    }

    @Test func progressIsAFractionAndOnlyWhileInstalling() {
        #expect(OuroUpdateSnapshot(state: .installing, progress: 1.4).progress == 1)
        #expect(OuroUpdateSnapshot(state: .installing).progress == nil)
        #expect(OuroUpdateSnapshot(state: .checking, progress: 0.4).progress == nil)
    }

    @Test func emptyWordsCountAsLeftOut() {
        let update = OuroUpdateSnapshot(state: .updateAvailable, current: "", version: "", message: "", whatsNew: .init(version: "1.4", text: ""), back: "")
        #expect(update == OuroUpdateSnapshot(state: .updateAvailable))
        #expect(update.actions == [.download])
        #expect(OuroUpdateSnapshot(state: .installed, whatsNew: .init(version: "", text: "Faster.")).whatsNew == .init(text: "Faster."))
        #expect(OuroUpdateState.updateAvailable.statusLine(appName: "Example", version: "") == "An update is available.")
    }

    /// The row a flow asks for comes back rounded to the screen's pixels, up to half a point short at one pixel a point.
    /// It must still hold what fitted in it.
    @Test(arguments: [8, 20] as [CGFloat]) func aRowRoundedToPixelsKeepsItsParts(_ spacing: CGFloat) {
        for scale in [1, 2, 3] as [CGFloat] {
            for first in 0..<30 {
                for second in 0..<30 {
                    let sizes = [CGSize(width: 60 + CGFloat(first) / 10, height: 20), CGSize(width: 80 + CGFloat(second) / 10, height: 20)]
                    let own = sizes[0].width + spacing + sizes[1].width
                    let given = (own * scale).rounded() / scale
                    let flow = OuroUpdateFlow.arrange(sizes, width: given, spacing: spacing, lineSpacing: 4) { sizes[$0] }
                    #expect(flow.size.height == 20, "\(sizes) in \(given)")
                    #expect(abs(flow.frames[1].minX - flow.frames[0].maxX - spacing) < 0.001)
                }
            }
        }
    }

    @Test func aFlowStartsARowWhenOneIsFullAndWrapsWhatIsWiderThanIt() {
        let sizes = [CGSize(width: 60, height: 20), CGSize(width: 60, height: 20), CGSize(width: 200, height: 20)]
        let flow = OuroUpdateFlow.arrange(sizes, width: 100, spacing: 8, lineSpacing: 4) { _ in CGSize(width: 100, height: 40) }
        #expect(flow.frames == [
            CGRect(x: 0, y: 0, width: 60, height: 20), CGRect(x: 0, y: 24, width: 60, height: 20), CGRect(x: 0, y: 48, width: 100, height: 40),
        ])
        #expect(flow.size == CGSize(width: 100, height: 88))
    }
}
