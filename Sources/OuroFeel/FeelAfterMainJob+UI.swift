#if canImport(XCTest) && os(iOS)
import Foundation
import OuroFeelCore
import XCTest

/// The screen the app opens on, seen again once its main job is done, when it can hold more than it ever does before (#736).
extension OuroFeel {
    struct MainJob {
        /// Names of buttons on the screen it starts on, by which that screen is known again.
        var opening: [String] = []
        /// How far down that screen was scrolled, in percent.
        var scrolledAtFirst: Int?
        /// How those buttons' places were drawn on that screen, and at the job's last step.
        var drawnAtFirst: [String: [UInt8]] = [:], drawnAtLast: [String: [UInt8]] = [:]
        /// No other page was saved since its last step, so the app is still where the job left it.
        var isLatest = false
        var isWatched = false
        /// How often the test had failed at its last step.
        var failures = 0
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
        if step == 1 {
            Self.mainJob.opening = openButtons().map(\.name)
            Self.mainJob.scrolledAtFirst = scrolled()
            Self.mainJob.drawnAtFirst = drawnAtTheOpening()
        }
        guard step > 1 else { return Self.mainJob.isLatest = false }
        guard !Self.mainJob.opening.isEmpty else { return gaveUp("no button was seen on the job's first screen to know it by") }
        Self.mainJob.isLatest = true
        Self.mainJob.drawnAtLast = drawnAtTheOpening()
        Self.mainJob.failures = Self.currentTest?.testRun?.totalFailureCount ?? 0
        guard !Self.mainJob.isWatched else { return }
        guard let test = Self.currentTest else { return gaveUp("XCTest didn't say which test is running") }
        Self.mainJob.isWatched = true
        test.addTeardownBlock { MainActor.assumeIsolated { saveAfterTheMainJob() } }
    }

    private func gaveUp(_ why: String) {
        print("Ouro Feel: the main screen wasn't saved after the main job, because \(why).")
    }

    private func saveAfterTheMainJob() {
        defer { Self.mainJob = MainJob() }
        guard Self.mainJob.isLatest else { return gaveUp("another page was saved since the job's last step") }
        guard Self.currentTest?.testRun?.totalFailureCount ?? 0 <= Self.mainJob.failures else { return gaveUp("the test failed after the job's last saved step") }
        guard app.state == .runningForeground else { return gaveUp("the app wasn't open when the test ended") }
        XCTContext.runActivity(named: "Ouro Feel: back where the main job starts") { _ in
            // Not getting there is no fault of the app's: the review says the screen wasn't seen again.
            let lenient = XCTExpectedFailure.Options()
            lenient.isStrict = false
            XCTExpectFailure("Ouro Feel couldn't go back to the main screen", options: lenient) {
                for turn in 0..<6 where !isBackAtTheStart(within: turn == 0 ? 0 : timeout) { goBack(turn) }
                guard isBackAtTheStart(within: timeout) else {
                    return gaveUp("it couldn't get back to the screen with \(Self.mainJob.opening.joined(separator: ", "))")
                }
                guard goesToItsTop() else { return gaveUp("the job left it scrolled and it couldn't be brought back to where it opens, so scroll it there at the end of the test") }
                _ = savePage(Self.afterMainJob)
            }
        }
    }

    private func isBackAtTheStart(within seconds: TimeInterval) -> Bool {
        let names = Self.mainJob.opening, end = Date().addingTimeInterval(seconds)
        while true {
            let drawnOver = drawnOver()
            // What covers the screen keeps its buttons from being pressed. Some may have gone, or moved below the edge.
            if names.count(where: { app.buttons[$0].firstMatch.exists && app.buttons[$0].firstMatch.isHittable && !drawnOver.contains($0) }) * 2 >= names.count { return true }
            if Date() >= end { return false }
            pause(0.5)
        }
    }

    /// A page is saved from where it is, and people come back to one where they left it, so what is above would be missed.
    /// One that opens scrolled, such as a chat at its newest message, stays where it is.
    private func goesToItsTop() -> Bool {
        guard Self.mainJob.scrolledAtFirst ?? 0 == 0 else { return true }
        var place = whereItSettles()
        for _ in 0..<20 {
            let down = scrolled()
            if down == 0 { break }
            dragAlongTheSide(from: 0.3, to: 0.85)
            let now = whereItSettles()
            if FeelPageScroll.isSame(now, place) { break }
            // With no scroll bar, nothing says whether it opens scrolled.
            if down == nil { return false }
            place = now
        }
        return scrolled() ?? 0 == 0
    }

    /// How far down the page is, in percent, by its scroll bar. Nil when it shows none.
    private func scrolled() -> Int? {
        guard let screen = readScreen() else { return nil }
        let window = Self.mainWindow(screen)
        var bars: [(height: CGFloat, percent: Int)] = []
        func look(_ node: any XCUIElementSnapshot) {
            if node.elementType == .other, node.frame.height > node.frame.width, window.intersects(node.frame), let value = node.value as? String,
               let bar = FeelWholeLines.scrollBar(value: value, label: node.label) { bars.append((node.frame.height, bar.percent)) }
            node.children.forEach(look)
        }
        look(screen)
        return bars.max { $0.height < $1.height }?.percent
    }

    private func drawnAtTheOpening() -> [String: [UInt8]] {
        guard let screen = readScreen(), let picture = picture() else { return [:] }
        let window = Self.mainWindow(screen)
        var drawn: [String: [UInt8]] = [:]
        for name in Self.mainJob.opening {
            let button = app.buttons[name].firstMatch
            guard button.exists, window.contains(button.frame) else { continue }
            drawn[name] = Self.gray(in: button.frame, of: picture, window: window)
        }
        return drawn
    }

    /// The first screen's buttons that something is still drawn over. XCUITest says a button can be pressed when all that
    /// covers it is a SwiftUI background, so this goes by the picture: the button's place is as the job's last step left it,
    /// and not as the first screen had it.
    private func drawnOver() -> Set<String> {
        Set(drawnAtTheOpening().filter { name, now in
            guard let first = Self.mainJob.drawnAtFirst[name], let last = Self.mainJob.drawnAtLast[name] else { return false }
            return FeelIdle.looksSame(now, last) && !FeelIdle.looksSame(now, first)
        }.keys)
    }

    /// One step back, the way a person would: the system's Back, a button in a bar or over the first screen that closes what is open,
    /// the tab they're on, or a swipe that puts a sheet away. Never one that could change what the app holds, such as
    /// Cancel on an order or Done beside a task.
    private func goBack(_ turn: Int) {
        // While something covers the first screen, an identifier that ends in "done" or "close" closes that, whatever its words:
        // Poopalz's says "Flush".
        let window = windowFrame, drawnOver = drawnOver()
        let isCovered = Self.mainJob.opening.contains { name in
            let button = app.buttons[name].firstMatch
            return button.exists && window.contains(button.frame) && (!button.isHittable || drawnOver.contains(name))
        }
        // A bar's button comes first: Done lower in a sheet may be a task's.
        let open = openButtons(240)
        for button in open.filter(\.isInBar) + open.filter({ !$0.isInBar }) where button.id == "BackButton"
            || (button.isInBar || isCovered) && ["back", "close", "done", "dismiss"].contains(button.label.lowercased())
            || isCovered && ["close", "done", "dismiss"].contains(button.id.lowercased().split { !$0.isLetter && !$0.isNumber }.last.map(String.init) ?? "") {
            let found = app.buttons[button.name].firstMatch
            if found.exists, found.isHittable { return found.tap() }
        }
        let bar = app.tabBars.firstMatch
        if turn.isMultiple(of: 2), bar.exists, bar.isHittable, let open = selectedTab() { return bar.buttons.element(boundBy: open.index).tap() }
        point(window.midX, window.minY + window.height * 0.12)
            .press(forDuration: 0.05, thenDragTo: point(window.midX, window.minY + window.height * 0.9))
    }

    /// The first buttons on screen that aren't tabs. A shut Duo's tabs are in a toolbar down its side.
    private func openButtons(_ most: Int = 6) -> [(name: String, id: String, label: String, isInBar: Bool)] {
        var found: [(name: String, id: String, label: String, isInBar: Bool)] = []
        guard let screen = readScreen() else { return [] }
        let window = Self.mainWindow(screen)
        func hasTheOpenTab(_ node: any XCUIElementSnapshot) -> Bool {
            node.elementType == .button && node.isSelected || node.children.contains(where: hasTheOpenTab)
        }
        func look(_ node: any XCUIElementSnapshot, isInBar: Bool) {
            let isInBar = isInBar || node.elementType == .navigationBar
            if [.tabBar, .keyboard].contains(node.elementType) || node.elementType == .toolbar && hasTheOpenTab(node) { return }
            // A query by a name of over 128 characters stops the test.
            let name = node.identifier.isEmpty ? node.label : node.identifier
            if node.elementType == .button, window.contains(node.frame), !name.isEmpty, name.count < 128, !found.contains(where: { $0.name == name }) {
                found.append((name, node.identifier, node.label, isInBar))
            }
            for child in node.children { look(child, isInBar: isInBar) }
        }
        look(screen, isInBar: false)
        return Array(found.prefix(most))
    }

    /// The test that is running. XCTest tells its observers when a test starts, which is before the first page is saved, and
    /// has no public name for it afterwards, so this asks the observer XCTest keeps for itself, as xctest-dynamic-overlay
    /// did. `_XCTCurrentTestCase` answers nil in Xcode 27.3.
    private static var currentTest: XCTestCase? {
        let center = XCTestObservationCenter.shared as NSObject, current = NSSelectorFromString("currentTestCase")
        guard center.responds(to: NSSelectorFromString("observers")), let observers = center.value(forKey: "observers") as? [NSObject] else { return nil }
        return observers.first { $0.responds(to: current) }?.perform(current)?.takeUnretainedValue() as? XCTestCase
    }
}
#endif
