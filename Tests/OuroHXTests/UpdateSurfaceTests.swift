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
}
