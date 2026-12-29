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

    @MainActor @Test func anAgentReadsAndOnlyChecks() {
        var checks = 0
        for state in OuroUpdateState.allCases {
            let snapshot = OuroUpdateSnapshot(state: state, current: "1.3", version: "1.4", progress: 0.4,
                                              message: "Working", whatsNew: .init(version: "1.4", text: "New"),
                                              back: "1.2")
            let agent = OuroUpdateAgent(update: snapshot, onCheck: { checks += 1 })
            #expect(agent.update.current == "1.3")
            #expect(agent.update.whatsNew?.text == "New")
            #expect(agent.update.back == "1.2")
            #expect(agent.update.progress == (state == .installing ? 0.4 : nil))
            let allowed = [OuroUpdateState.notChecked, .current, .installed, .failed].contains(state)
            #expect(agent.actions == (allowed ? ["check"] : []))
            #expect(agent.check() == allowed)
        }
        #expect(checks == 4)
        let noCheck = OuroUpdateAgent(update: .init(state: .current))
        #expect(noCheck.actions.isEmpty)
        #expect(!noCheck.check())
    }
}
