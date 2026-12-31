#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// What a page holds is still there after its layout is swapped (`OuroKeptState`).
@MainActor @Suite struct KeptStateTests {
    @Observable final class Shell { var wide = false }
    final class Seen { var values: [Int] = [] }
    final class Dismissals {
        var rows: [Int: Int] = [:]
        func report(for row: Int) { rows[row, default: 0] += 1 }
    }

    private func open(_ sheet: OuroBookSheetItem, for row: Int, in kept: OuroKeptStates, dismissals: Dismissals) {
        sheet.opens(after: kept.hold("row", sheet), onDismiss: { dismissals.report(for: row) })
    }

    /// Counts its own appearances in kept state and in plain `@State`.
    struct Page: View {
        let kept: Seen
        let plain: Seen
        @OuroKeptState private var count = 0
        @State private var lost = 0

        var body: some View {
            Text("\(count)").onAppear {
                count += 1
                lost += 1
                kept.values.append(count)
                plain.values.append(lost)
            }
        }
    }

    struct Shells: View {
        let shell: Shell
        let page: Page
        var body: some View { if shell.wide { HStack { page } } else { VStack { page } } }
    }

    private func swap(_ root: (Shells) -> some View) async throws -> (kept: [Int], plain: [Int]) {
        let (shell, kept, plain) = (Shell(), Seen(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: AnyView(root(Shells(shell: shell, page: Page(kept: kept, plain: plain)))))
        for wide in [false, true, false] {
            let before = kept.values.count
            shell.wide = wide
            for _ in 0..<100 where kept.values.count == before {
                window.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        return (kept.values, plain.values)
    }

    @Test func aSwappedLayoutKeepsItsState() async throws {
        let seen = try await swap { $0.ouroKeepsState() }
        #expect(seen.kept == [1, 2, 3])
        #expect(seen.plain == [1, 1, 1], "if @State survives a swap, OuroKeptState has no reason to exist")
    }

    @Test func aFoldReaderKeepsItToo() async throws {
        #expect(try await swap { shells in OuroFoldReader { _, _ in shells } }.kept == [1, 2, 3])
    }

    @Observable final class Route { var id: String? = "soup" }

    struct Pages: View {
        let shell: Shell
        let route: Route
        let page: Page
        var body: some View {
            Group {
                if let id = route.id {
                    if shell.wide { HStack { page.ouroKeptPage(id) } } else { VStack { page.ouroKeptPage(id) } }
                } else {
                    Text("Elsewhere")
                }
            }
            .ouroKeepsState(layout: shell.wide)
        }
    }

    /// A page is kept through a swapped layout, apart from the next page, and starts afresh once it has been left.
    @Test func aPageIsKeptUntilItIsLeft() async throws {
        let (shell, route, kept) = (Shell(), Route(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Pages(shell: shell, route: route, page: Page(kept: kept, plain: Seen())))
        try await settle(window) { kept.values.count == 1 }
        shell.wide = true
        try await settle(window) { kept.values.count == 2 }
        #expect(kept.values == [1, 2])
        // For a second after a swap the page may be built twice; after that, back and in again at once is another visit.
        try await settle(window, tries: 110)
        route.id = nil
        try await settle(window, tries: 5)
        route.id = "soup"
        try await settle(window) { kept.values.count == 3 }
        #expect(kept.values == [1, 2, 1])
    }

    @Test func withNothingAroundItIsPlainState() async throws {
        #expect(try await swap { $0 }.kept == [1, 1, 1])
    }

    @Test func forgettingASheetLeavesTheRest() {
        let states = OuroKeptStates()
        let sheet = OuroKeptStates.scope(in: "", of: Page.self)
        let inner = OuroKeptStates.scope(in: sheet, of: Shells.self)
        let next = OuroKeptStates.scope(in: "", of: Shells.self)
        for scope in ["", sheet, inner, next] { states.box(scope + "typed", initial: "").value = "maya" }
        states.forget(scope: sheet)
        #expect(["", sheet, inner, next].map { states.box($0 + "typed", initial: "").value } == ["maya", "", "", "maya"])
    }

    private func settle(_ window: NSWindow, tries: Int = 100, until done: () -> Bool = { false }) async throws {
        for _ in 0..<tries where !done() {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    enum Kind: CaseIterable { case ouroSheet, ouroFoldSheet }

    struct SheetPage: View {
        let kind: Kind
        let seen: Seen
        let close: Shell
        @OuroKeptState private var open = false
        var body: some View {
            Group {
                switch kind {
                case .ouroSheet: Text("Page").ouroSheet(isPresented: $open, title: "Note") { Note(seen: seen) }
                case .ouroFoldSheet: Text("Page").ouroFoldSheet(isPresented: $open) { Note(seen: seen) }
                }
            }
            .task { if seen.values.isEmpty { open = true } }
            .onChange(of: close.wide) { open.toggle() }
        }
    }

    struct SheetShells: View {
        let shell: Shell
        let page: SheetPage
        var body: some View { Group { if shell.wide { HStack { page } } else { VStack { page } } }.ouroKeepsState() }
    }

    /// The layout is swapped twice with a sheet open: it comes back each time with what was typed. Closed and opened
    /// again, it is empty.
    @Test(arguments: Kind.allCases) func anOpenSheetKeepsWhatWasTyped(kind: Kind) async throws {
        let (shell, toggle, seen) = (Shell(), Shell(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: SheetShells(shell: shell, page: SheetPage(kind: kind, seen: seen, close: toggle)))
        try await settle(window) { seen.values.count == 1 }
        for wide in [true, false] {
            let before = seen.values.count
            shell.wide = wide
            try await settle(window) { seen.values.count > before }
            try await settle(window, tries: 25)
        }
        #expect(seen.values == [0, 1, 2])
        toggle.wide.toggle()
        try await settle(window, tries: 25)
        toggle.wide.toggle()
        try await settle(window) { seen.values.count == 4 }
        #expect(seen.values.last == 0, "closed and opened again, it should be empty")
        toggle.wide.toggle()
        try await settle(window, tries: 25)
    }

    @Observable final class Rows {
        var ids = [1, 2]
        var open: Int?
    }

    struct Note: View {
        let seen: Seen
        @OuroKeptState private var typed = 0
        var body: some View { Text("\(typed)").onAppear { seen.values.append(typed); typed += 1 } }
    }

    struct Row: View {
        let id: Int
        let rows: Rows
        let seen: Seen
        var body: some View {
            Text("\(id)").ouroFoldSheet(isPresented: Binding(get: { rows.open == id }, set: { if !$0 { rows.open = nil } })) { Note(seen: seen) }
        }
    }

    struct List: View {
        let rows: Rows
        let seen: Seen
        var body: some View { VStack { ForEach(rows.ids, id: \.self) { Row(id: $0, rows: rows, seen: seen) } }.ouroKeepsState() }
    }

    /// The last layout to show a sheet has it; the one before has been replaced, until it shows the sheet again.
    @Test func aSheetBelongsToTheLastLayoutToShowIt() {
        let (kept, tabs, page, other) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem())
        kept.hold("sheet", tabs)
        kept.hold("another", other)
        kept.hold("sheet", page)
        #expect([tabs, page, other].map(\.replaced) == [true, false, false])
        kept.hold("sheet", tabs)
        #expect([tabs, page, other].map(\.replaced) == [false, true, false])
    }

    /// A sheet that closed is reported once, by the layout that has it, and another row's sheet reports for itself (#741).
    @Test func aSheetIsReportedOnceByTheLayoutThatHasIt() async {
        let (kept, tabs, page) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem())
        tabs.opens(after: kept.hold("sheet", tabs))
        tabs.shows()
        kept.places.swap()
        page.arrives(in: kept.places)
        page.opens(after: kept.hold("sheet", page))
        page.shows()
        await nextTurn()
        // The new layout's closes while the old one is still fading out, which then goes with the sheet closed.
        page.closes()
        #expect(page.takeDismissal())
        #expect(!tabs.ownerWent(open: false) && !page.takeDismissal())

        let (first, second) = (OuroBookSheetItem(), OuroBookSheetItem())
        first.opens(after: kept.hold("row", first))
        second.opens(after: kept.hold("row", second))
        first.closes()
        await nextTurn()
        #expect(second.takeDismissal())
        #expect(first.takeDismissal())
    }

    /// A row's sheet opened while the row beside it still has its own open is another sheet: each is reported (#741).
    @Test func rowsWithTheirSheetsOpenTogetherEachReport() async {
        let (kept, first, second) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem())
        first.opens(after: kept.hold("row", first))
        first.shows()
        await nextTurn()
        second.opens(after: kept.hold("row", second))
        second.shows()
        await nextTurn()
        #expect(first.takeDismissal() && second.takeDismissal())
    }

    /// Two rows keep their own reports when layout changes while both sheets are open or waiting.
    @Test func rowsOpenAcrossALayoutChangeReportOnlyShownSheetsToTheirOwners() async {
        let (kept, reports, now) = (OuroKeptStates(), Dismissals(), ContinuousClock.Instant.responsive)
        let (first, second, nextFirst, nextSecond) = (OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem())
        first.arrives(in: kept.places, at: now - .seconds(20))
        open(first, for: 1, in: kept, dismissals: reports)
        first.shows()
        second.arrives(in: kept.places, at: now - .seconds(20))
        open(second, for: 2, in: kept, dismissals: reports)
        second.shows()

        kept.places.swap(at: now)
        _ = first.ownerWent(open: true)
        _ = second.ownerWent(open: true)
        nextFirst.arrives(in: kept.places, at: now)
        open(nextFirst, for: 1, in: kept, dismissals: reports)
        nextSecond.arrives(in: kept.places, at: now)
        open(nextSecond, for: 2, in: kept, dismissals: reports)
        await nextTurn()

        first.leaves()
        second.leaves()
        #expect(!nextFirst.waitsBehindPrevious)
        nextFirst.shows()
        #expect(nextSecond.waitsBehindPrevious)
        nextFirst.closes()
        nextFirst.leaves()
        nextFirst.reportDismissal()
        #expect(!nextSecond.waitsBehindPrevious)
        nextSecond.shows()
        nextSecond.closes()
        nextSecond.leaves()
        nextSecond.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 1])
    }

    @Test func dismissalUsesTheOwnersCurrentCallback() {
        let (sheet, reports) = (OuroBookSheetItem(), Dismissals())
        sheet.opens(after: nil, onDismiss: { reports.report(for: 1) })
        sheet.refreshDismissal { reports.report(for: 2) }
        sheet.shows()
        sheet.closes()
        sheet.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [0, 1])
    }

    @Test func aShownRowsDismissalSurvivesAnUnshownSuccessorAmongPeers() async {
        let (kept, reports) = (OuroKeptStates(), Dismissals())
        let (first, second, nextFirst, nextSecond) = (OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem())
        let (firstOpen, secondOpen) = (Shell(), Shell())
        firstOpen.wide = true
        secondOpen.wide = true
        for sheet in [first, nextFirst] { sheet.isPresented = { firstOpen.wide } }
        for sheet in [second, nextSecond] { sheet.isPresented = { secondOpen.wide } }
        for (row, sheet) in [(1, first), (2, second)] {
            sheet.arrives(in: kept.places)
            open(sheet, for: row, in: kept, dismissals: reports)
            sheet.movesToPage()
        }

        kept.places.swap()
        #expect(!first.ownerWent(open: true) && !second.ownerWent(open: true))
        for (row, sheet) in [(2, nextSecond), (1, nextFirst)] {
            sheet.arrives(in: kept.places)
            open(sheet, for: row, in: kept, dismissals: reports)
        }
        await nextTurn()
        nextSecond.shows()
        #expect(nextFirst.waitsBehindPrevious)
        firstOpen.wide = false
        nextFirst.closes()
        nextFirst.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 0])

        secondOpen.wide = false
        nextSecond.closes()
        nextSecond.leaves()
        nextSecond.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 1])
    }

    /// A removed row's shown sheet reports to that row, not the next row in the same layout.
    @Test func removingARowDoesNotGiveItsDismissalToTheNextRow() async {
        let (kept, reports) = (OuroKeptStates(), Dismissals())
        let (removed, next) = (OuroBookSheetItem(), OuroBookSheetItem())
        removed.arrives(in: kept.places)
        open(removed, for: 1, in: kept, dismissals: reports)
        removed.shows()
        #expect(removed.ownerWent(open: true))
        removed.notifyDismissal()

        next.arrives(in: kept.places)
        open(next, for: 2, in: kept, dismissals: reports)
        await nextTurn()
        next.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 0])

        open(next, for: 2, in: kept, dismissals: reports)
        next.shows()
        next.closes()
        next.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 1])
    }

    @Test func removingAnOpenRowDoesNotHandItsSheetToAPeer() {
        let (kept, reports, first, second) = (OuroKeptStates(), Dismissals(), OuroBookSheetItem(), OuroBookSheetItem())
        for (row, sheet) in [(1, first), (2, second)] {
            sheet.arrives(in: kept.places)
            open(sheet, for: row, in: kept, dismissals: reports)
            sheet.movesToPage()
        }
        #expect(second.ownerWent(open: true))
        second.notifyDismissal()
        #expect(second.handsBack() == nil)
        first.closes()
        first.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0]] == [1, 1])
    }

    @Test func aPageSheetDoesNotBlockAnotherRowsSystemSheet() {
        let (kept, page, system) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem())
        page.opens(after: kept.hold("row", page))
        page.movesToPage()
        system.opens(after: kept.hold("row", system))
        #expect(!system.waitsBehindPrevious)
    }

    /// Of three rows opened together, a refused sheet never reports a close that nobody saw.
    @Test func threeOpenRowsOnlyReportSheetsThatWereShown() async {
        let (kept, reports) = (OuroKeptStates(), Dismissals())
        let (first, second, third) = (OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem())
        for (row, sheet) in [(1, first), (2, second), (3, third)] {
            sheet.arrives(in: kept.places)
            open(sheet, for: row, in: kept, dismissals: reports)
        }
        first.shows()
        first.holdNextBack()
        #expect(third.ahead === second)
        #expect(second.waitsBehindPrevious && third.waitsBehindPrevious)
        first.leaves()
        #expect(!second.waitsBehindPrevious && third.waitsBehindPrevious)
        first.closes()
        first.reportDismissal()
        await nextTurn()
        second.shows()
        #expect(third.waitsBehindPrevious)
        second.leaves()
        second.closes()
        #expect(!third.waitsBehindPrevious)
        second.reportDismissal()
        #expect(!third.ownerWent(open: false))
        third.reportDismissal()
        #expect([reports.rows[1, default: 0], reports.rows[2, default: 0], reports.rows[3, default: 0]] == [1, 1, 0])
    }

    /// The first row stays on screen through a change of layout, and the second's sheet opens over it: one loaded a moment
    /// after the change, or one that came with it and opens long after (#791).
    @Test(arguments: [(2.0, 2.0), (2.5, 0.9), (3, 0), (6, 0)]) func aRowThatStayedThroughAChangeKeepsItsReport(changed: Double, arrived: Double) async {
        let (kept, first, second, now) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), ContinuousClock.Instant.responsive)
        first.arrives(in: kept.places, at: now - .seconds(20))
        first.opens(after: kept.hold("row", first))
        await nextTurn()
        kept.places.swap(at: now - .seconds(changed))
        second.arrives(in: kept.places, at: now - .seconds(changed - arrived))
        second.opens(after: kept.hold("row", second))
        await nextTurn()
        #expect(first.takeDismissal() && second.takeDismissal())
    }

    /// The second row came with one change of layout and both rows stay through the next, just before its sheet opens (#791).
    @Test func rowsFromTwoLayoutsThatStayKeepTheirReports() async {
        let (kept, first, second, now) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), ContinuousClock.Instant.responsive)
        first.arrives(in: kept.places, at: now - .seconds(100))
        kept.places.swap(at: now - .seconds(60))
        second.arrives(in: kept.places, at: now - .seconds(60))
        first.opens(after: kept.hold("row", first))
        await nextTurn()
        kept.places.swap(at: now - .milliseconds(500))
        second.opens(after: kept.hold("row", second))
        await nextTurn()
        #expect(first.takeDismissal() && second.takeDismissal())
    }

    /// Opening a Duo changes the layout more than once: the view that came with the first change still has the sheet of the
    /// one it replaced, after the second.
    @Test func aLayoutKeepsItsSheetThroughASecondChange() async {
        let (kept, old, new, now) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), ContinuousClock.Instant.responsive)
        old.arrives(in: kept.places, at: now - .seconds(20))
        old.opens(after: kept.hold("sheet", old))
        await nextTurn()
        kept.places.swap(at: now - .milliseconds(600))
        new.arrives(in: kept.places, at: now - .milliseconds(600))
        kept.places.swap(at: now - .milliseconds(200))
        new.opens(after: kept.hold("sheet", new))
        await nextTurn()
        #expect(!old.takeDismissal() && new.takeDismissal())
    }

    /// Back to a layout that hadn't left yet and opens its sheet only then, whether it came moments ago, long ago or first.
    @Test(arguments: [(0.9, true), (60, true), (60, false)]) func aLayoutThatComesBackHasTheOthersSheet(arrived: Double, withAChange: Bool) async {
        let (kept, one, two, now) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), ContinuousClock.Instant.responsive)
        if withAChange { kept.places.swap(at: now - .seconds(arrived)) }
        one.arrives(in: kept.places, at: now - .seconds(arrived))
        kept.places.swap(at: now - .milliseconds(600))
        two.arrives(in: kept.places, at: now - .milliseconds(600))
        two.opens(after: kept.hold("sheet", two))
        await nextTurn()
        kept.places.swap(at: now - .milliseconds(300))
        one.opens(after: kept.hold("sheet", one))
        await nextTurn()
        #expect(!two.takeDismissal() && one.takeDismissal())
    }

    /// A fade that turns back half way, from the next layout or from a third with the second gone: the old layout never left,
    /// so its view isn't told, and has its sheet again (#741).
    @Test(arguments: [false, true]) func aLayoutThatComesBackReportsItsSheet(throughAnother: Bool) async {
        let (kept, old, between, new) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem(), OuroBookSheetItem())
        old.arrives(in: kept.places)
        old.opens(after: kept.hold("sheet", old))
        old.shows()
        if throughAnother {
            kept.places.swap()
            between.arrives(in: kept.places)
            between.opens(after: kept.hold("sheet", between))
            between.shows()
            await nextTurn()
        }
        kept.places.swap()
        new.arrives(in: kept.places)
        new.opens(after: kept.hold("sheet", new))
        new.shows()
        await nextTurn()
        #expect(!between.ownerWent(open: true) && between.handsBack() == nil)
        #expect(!new.ownerWent(open: true))
        #expect(new.handsBack() === old)
        _ = kept.hold("sheet", old)
        #expect(!old.replaced && new.handsBack() == nil)
        old.closes()
        #expect(old.takeDismissal())
        #expect(!old.takeDismissal() && !new.takeDismissal())
    }

    /// Two layouts that took turns and have both gone leave nothing to hand the sheet back to, and the search for one ends (#741).
    @Test func layoutsThatTookTurnsAndWentHandNothingBack() {
        let (kept, first, second) = (OuroKeptStates(), OuroBookSheetItem(), OuroBookSheetItem())
        for sheet in [first, second, first] { sheet.opens(after: kept.hold("sheet", sheet)) }
        _ = second.ownerWent(open: true)
        _ = first.ownerWent(open: true)
        #expect(first.handsBack() == nil)
    }

    private func nextTurn() async { for _ in 0..<5 { await Task.yield() } }

    /// One that closed in the same update as its view went is reported as the view goes (#741).
    @Test func aSheetThatClosedAsItsViewWentIsReported() {
        let sheet = OuroBookSheetItem()
        sheet.opens(after: nil)
        sheet.shows()
        #expect(sheet.ownerWent(open: false))
        #expect(!sheet.ownerWent(open: false) && !sheet.takeDismissal())
    }

    /// Each row has the same sheet. One row's text is never in another's, even when the first row went with its sheet open.
    @Test(arguments: [false, true]) func aRowsSheetStartsEmpty(firstRowGoes: Bool) async throws {
        let (rows, seen) = (Rows(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: List(rows: rows, seen: seen))
        try await settle(window, tries: 5)
        rows.open = 1
        try await settle(window) { seen.values.count == 1 }
        if firstRowGoes { rows.ids = [2] } else { rows.open = nil }
        try await settle(window, tries: 25)
        rows.open = 2
        try await settle(window) { seen.values.count == 2 }
        #expect(seen.values == [0, 0])
        rows.open = nil
        try await settle(window, tries: 25)
    }
}
#endif
