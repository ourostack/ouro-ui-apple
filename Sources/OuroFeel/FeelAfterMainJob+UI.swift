#if canImport(XCTest) && os(iOS)
import Foundation
import OuroFeelCore
import XCTest

/// The screen the app opens on, seen again once its main job is done, when it can hold more than it ever does before (#736).
extension OuroFeel {
    struct MainJob {
        /// Names of buttons on the screen it starts on, by which that screen is known again.
        var opening: [String] = []
        /// No other page was saved since its last step, so the app is still where the job left it.
        var isLatest = false
        var isWatched = false
    }
    static var mainJob = MainJob()
    static var lastPageSaved = ""
    static let afterMainJob = "After the main job"

    /// Told each page as it's saved. A test that ends on the last step of the main job goes back to the job's first screen
    /// by itself and saves it again, so no app sets this up.
    func follow(_ page: String) {
        Self.lastPageSaved = page
        guard let step = page.lowercased().firstMatch(of: /^main job (\d+)\b/).flatMap({ Int($0.output.1) }) else {
            Self.mainJob.isLatest = false
            return
        }
        if step == 1 { Self.mainJob.opening = openButtons().map(\.name) }
        Self.mainJob.isLatest = step > 1 && !Self.mainJob.opening.isEmpty
        guard Self.mainJob.isLatest, !Self.mainJob.isWatched, let test = Self.currentTest else { return }
        Self.mainJob.isWatched = true
        test.addTeardownBlock { MainActor.assumeIsolated { saveAfterTheMainJob() } }
    }

    private func saveAfterTheMainJob() {
        defer { Self.mainJob = MainJob() }
        guard Self.mainJob.isLatest, app.state == .runningForeground else { return }
        XCTContext.runActivity(named: "Ouro Feel: back where the main job starts") { _ in
            for turn in 0..<6 where !isBackAtTheStart(within: turn == 0 ? 0 : timeout) { goBack(turn) }
            // Not getting there is no fault of the app's: the review says the screen wasn't seen again.
            if isBackAtTheStart(within: timeout) { _ = savePage(Self.afterMainJob) }
        }
    }

    private func isBackAtTheStart(within seconds: TimeInterval) -> Bool {
        let names = Self.mainJob.opening, end = Date().addingTimeInterval(seconds)
        while true {
            // What covers the screen keeps its buttons from being pressed. Some may have gone, or moved below the edge.
            if names.count(where: { app.buttons[$0].firstMatch.exists && app.buttons[$0].firstMatch.isHittable }) * 2 >= names.count { return true }
            if Date() >= end { return false }
            pause(0.5)
        }
    }

    /// One step back, the way a person would: the button that says so, the tab they're on, or a swipe that puts a sheet away.
    private func goBack(_ turn: Int) {
        let buttons = openButtons(240)
        for word in ["backbutton", "back", "close", "xmark", "dismiss", "done", "finish", "ok", "cancel"] {
            for button in buttons where button.words.contains(word) {
                let found = app.buttons[button.name].firstMatch
                if found.exists, found.isHittable { return found.tap() }
            }
        }
        let bar = app.tabBars.firstMatch
        if turn.isMultiple(of: 2), bar.exists, bar.isHittable, let open = selectedTab() { return bar.buttons.element(boundBy: open.index).tap() }
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    }

    /// The first buttons on screen that aren't tabs, with the words each goes by: all it says, and each part of its identifier.
    private func openButtons(_ most: Int = 6) -> [(name: String, words: Set<String>)] {
        var found: [(name: String, words: Set<String>)] = []
        guard let screen = readScreen() else { return [] }
        func look(_ node: any XCUIElementSnapshot) {
            if node.elementType == .tabBar || node.elementType == .keyboard { return }
            // A query by a name of over 128 characters stops the test.
            let name = node.identifier.isEmpty ? node.label : node.identifier
            if node.elementType == .button, screen.frame.contains(node.frame), !name.isEmpty, name.count < 128, !found.contains(where: { $0.name == name }) {
                found.append((name, Set(node.identifier.lowercased().split { !$0.isLetter }.map(String.init) + [node.label.lowercased()])))
            }
            node.children.forEach(look)
        }
        look(screen)
        return Array(found.prefix(most))
    }

    /// The test that is running. XCTest tells its observers when a test starts, which is before the first page is saved, and
    /// has no public name for it afterwards; swift-issue-reporting asks the same way.
    private static var currentTest: XCTestCase? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_XCTCurrentTestCase") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> AnyObject?).self)() as? XCTestCase
    }
}
#endif
