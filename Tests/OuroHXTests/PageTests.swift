import OuroA2UI
@testable import OuroHX
import SwiftUI
import Testing

/// What an ``OuroPage`` works out by itself: one refresh at a time, whether its title fits, and where a reader's row has gone.
@Suite @MainActor struct PageTests {
    // MARK: Refreshing

    @Test func askingWhileItAsksDoesNothing() async {
        let refresh = OuroPageRefresh(), (wait, finish) = AsyncStream.makeStream(of: Never.self)
        var heard = 0
        for _ in 0..<3 { refresh.ask { heard += 1; for await _ in wait {} } }
        #expect(refresh.isAsking, "the spinner starts at once")
        while heard == 0 { await Task.yield() }
        refresh.ask { heard += 1 }
        finish.finish()
        while refresh.isAsking { await Task.yield() }
        #expect(heard == 1 && refresh.asked == 1)
        refresh.ask { heard += 1 }
        while refresh.isAsking { await Task.yield() }
        #expect(heard == 2, "once it has been answered it can be asked again")
    }

    @Test func aPullThatEndsEarlyDoesntStopTheRefresh() async {
        let refresh = OuroPageRefresh(), (wait, finish) = AsyncStream.makeStream(of: Never.self)
        var finished = false
        let pull = Task {
            refresh.ask {
                for await _ in wait {}
                finished = !Task.isCancelled
            }
            await refresh.ended()
        }
        while !refresh.isAsking { await Task.yield() }
        pull.cancel()
        await pull.value
        finish.finish()
        while refresh.isAsking { await Task.yield() }
        #expect(finished)
    }

    // MARK: The title

    @Test func aTitleKeepsClearOfTheButtonOnBothSides() {
        func fits(_ width: CGFloat, _ height: CGFloat = 22, button: Bool) -> Bool {
            OuroPageMetrics.titleFits(CGSize(width: width, height: height), width: 390, hasButton: button)
        }
        #expect(fits(358, button: false) && !fits(359, button: false))
        #expect(fits(270, button: true) && !fits(271, button: true))
        #expect(!fits(100, 45, button: false), "larger text than the bar is tall")
    }

    // MARK: The reader's row

    private func rows(_ all: KeyValuePairs<String, CGFloat>) -> [OuroPagePlace.Row] {
        var y: CGFloat = 0
        return all.map { id, height in
            defer { y += height }
            return .init(id: AnyHashable(id), top: y, bottom: y + height)
        }
    }

    @Test func thePageGoesWithTheReadersRow() {
        let was = rows(["a": 100, "b": 100, "c": 100])
        func move(_ now: KeyValuePairs<String, CGFloat>, at line: CGFloat) -> CGFloat { OuroPagePlace.move(from: was, to: rows(now), line: line) }
        #expect(move(["new": 60, "a": 100, "b": 100, "c": 100], at: 150) == 60)
        #expect(move(["new": 60, "a": 100, "b": 100, "c": 100], at: 0) == 0, "at the very top the new ones show")
        #expect(move(["a": 100, "b": 100, "new": 60, "c": 100], at: 150) == 0, "new ones below move nothing")
        #expect(move(["a": 140, "b": 100, "c": 100], at: 150) == 40, "one above that grew")
        #expect(move(["a": 100, "c": 100], at: 150) == -100, "its row has gone, and the next one stays")
        #expect(move(["a": 130], at: 150) == 30, "with none after it, the last one before it")
        #expect(move(["x": 100], at: 150) == 0)
        #expect(move(["b": 100, "c": 100], at: 100) == -100)
        #expect(move(["c": 100], at: 120) == -120, "never past the top")
    }

    /// SwiftUI can lay a page out more than once before it scrolls.
    @Test func twoLayoutsBeforeOneScrollAddUp() {
        let place = OuroPagePlace()
        place.saw(.init(top: 140, inset: 10))
        _ = place.laid(rows(["a": 100, "b": 100]), width: 300)
        #expect(place.follow() == nil)
        _ = place.laid(rows(["new": 50, "a": 100, "b": 100]), width: 300)
        _ = place.laid(rows(["newer": 30, "new": 50, "a": 100, "b": 100]), width: 300)
        #expect(place.follow() == 230, "counted from under the bar")
        #expect(place.follow() == nil)
        _ = place.laid(rows(["newer": 90, "new": 150, "a": 300, "b": 300]), width: 100)
        #expect(place.follow() == nil, "a new width isn't news")
    }

    #if os(macOS)
    struct Feed: View {
        struct Row: Identifiable { let id: Int, height: CGFloat }
        @MainActor @Observable final class Model {
            var rows = (0..<40).map { Row(id: $0, height: 50) }
            var isRefreshing = false
            /// Where the window last showed each row, from its top.
            @ObservationIgnored var tops: [Int: CGFloat] = [:]
        }
        let model: Model
        var body: some View {
            OuroPage("Visits", layout: .edge, isRefreshing: model.isRefreshing) {} content: {
                ForEach(model.rows) { row in
                    Text("Visit \(row.id)").frame(height: row.height)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { model.tops[row.id] = $0 }
                }
            }
        }
    }

    private func scroll(in view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scroll(in: $0) }.first }

    @MainActor @Observable final class Screens { var tree = Screens.page("home")
        static func page(_ id: String) -> ComposedNode {
            ComposedNode(id: id, component: "Screen.Page", props: ["title": .string(id)], children: (0..<60).map {
                ComposedNode(id: "\(id)-\($0)", component: "Text", props: ["text": .string("\(id) \($0)")])
            })
        }
    }
    struct Screen: View {
        let screens: Screens
        var body: some View { OuroScreen(screens.tree, onEvent: { _ in screens.tree }, onProblems: { Issue.record("\($0)") }) }
    }

    /// In a stack or a centred group too, what somebody reads stays when rows come in above it.
    @Test(arguments: ["Stack", "Screen.Centered"]) func rowsInAGroupComeInAboveAReader(_ holder: String) async throws {
        func tree(_ rows: [Int]) -> ComposedNode {
            ComposedNode(id: "page", component: "Screen.Page", props: ["title": .string("Visits")], children: [
                ComposedNode(id: "group", component: holder, props: [:], children: rows.map { ComposedNode(id: "row-\($0)", component: "Text", props: ["text": .string("Visit \($0)")]) }),
            ])
        }
        let screens = Screens()
        screens.tree = tree(Array(0..<60))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 360, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Screen(screens: screens).ouroTheme(.pearl))
        window.alphaValue = 0 // nobody needs to see it
        window.orderBack(nil)
        defer { window.close() }

        for _ in 0..<100 where window.contentView.flatMap(scroll) == nil { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
        let page = try #require(window.contentView.flatMap(scroll)), content = try #require(page.documentView)
        page.contentView.scroll(to: CGPoint(x: 0, y: 500))
        page.reflectScrolledClipView(page.contentView)
        try await Task.sleep(for: .milliseconds(300))
        let tall = content.frame.height
        screens.tree = tree([100, 101, 102] + Array(0..<60))
        for _ in 0..<100 where content.frame.height == tall { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(300))
        let added = content.frame.height - tall
        #expect(added > 20)
        #expect(abs(page.contentView.bounds.minY - 500 - added) < 0.5, "the page went to \(page.contentView.bounds.minY) for \(added) of new rows")
    }

    /// A row pressed far down can open another page, which has to start at its own top.
    @Test func anotherPageStartsAtItsTop() async throws {
        let screens = Screens()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 360, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Screen(screens: screens).ouroTheme(.pearl))
        window.alphaValue = 0 // nobody needs to see it
        window.orderBack(nil)
        defer { window.close() }
        func top() -> CGFloat? { window.contentView.flatMap(scroll)?.contentView.bounds.minY }

        for _ in 0..<100 where top() == nil { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
        let page = try #require(window.contentView.flatMap(scroll))
        page.contentView.scroll(to: CGPoint(x: 0, y: 500))
        page.reflectScrolledClipView(page.contentView)
        try await Task.sleep(for: .milliseconds(300))
        #expect(top() == 500)
        screens.tree = Screens.page("settings")
        for _ in 0..<100 where top() != 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(top() == 0)
    }

    /// The page on a real window, where rows come in above what somebody reads.
    @Test(arguments: [CGFloat(0), 730]) func rowsThatComeInAboveMoveNothingThatSomeoneReads(_ start: CGFloat) async throws {
        let model = Feed.Model()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 360, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Feed(model: model).ouroTheme(.pearl))
        window.alphaValue = 0 // nobody needs to see it
        window.orderBack(nil)
        defer { window.close() }

        func until(_ done: () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
            try #require(done())
        }
        try await until { model.tops[0] != nil }
        let page = try #require(window.contentView.flatMap(scroll))
        try await Task.sleep(for: .milliseconds(200))
        page.contentView.scroll(to: CGPoint(x: 0, y: start))
        page.reflectScrolledClipView(page.contentView)
        try await Task.sleep(for: .milliseconds(300))
        let reading = Int(start / 50), top = try #require(model.tops[reading])

        model.rows.insert(contentsOf: [.init(id: 100, height: 70), .init(id: 101, height: 33)], at: 0)
        var seen: [CGFloat] = []
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(5))
            seen.append(try #require(model.tops[reading]))
        }
        if start == 0 {
            #expect(seen.last == top + 103, "someone at the top sees the new ones")
            #expect(page.contentView.bounds.minY == 0)
        } else {
            #expect(seen.allSatisfy { abs($0 - top) < 0.5 }, "their row was at \(top), then \(Set(seen))")
            #expect(abs(page.contentView.bounds.minY - start - 103) < 0.5)
        }
    }
    #endif
}
