public import SwiftUI
import Synchronization
#if canImport(UIKit)
import UIKit
#endif

/// Where a person was on a page (the scroll place, the focused field and its caret), handed from the layout that goes
/// to the one that takes its place. ``OuroKeptState`` keeps values a view sets; these are set by the system, and must
/// not come back on a later visit to the page: only a change of layout hands a place over.
extension View {
    /// One page of an app, for the layouts that each show it: what is inside (``OuroKeptState``, the scroll place, the
    /// focused field) is kept apart from every other page's, handed to the next layout that shows this page, and
    /// forgotten once the person has left it. Put it where the app turns a route into a page:
    ///
    /// ```swift
    /// page(for: route).ouroKeptPage(route.id)
    /// ```
    ///
    /// So two recipes open on two tabs don't share an open sheet, and a page opened again starts afresh. Give each page
    /// that can be open at once an ID of its own: after a swap, two with one ID can't be told apart.
    public func ouroKeptPage(_ id: String) -> some View { modifier(OuroKeptPage(id: id)) }

    /// Keeps this scroll view's place when the layout is swapped, and when its width changes and its text wraps anew:
    ///
    /// ```swift
    /// ScrollView { ForEach(steps) { StepCard($0).ouroScrollMark($0.id) } }
    ///     .ouroKeepsScroll("recipe.\(recipe.id)")
    /// ```
    ///
    /// The place is how far the top of the screen is between one ``SwiftUICore/View/ouroScrollMark(_:)`` and the next,
    /// so it holds when what is above has another height. With no marks it is how far down the page it is.
    ///
    /// Put it on a vertical `ScrollView`, inside a ``SwiftUICore/View/ouroKeepsState()`` or an ``OuroFoldReader``. It
    /// sets the scroll view's `.scrollPosition`: a page that scrolls itself passes its own `position` here instead of
    /// setting that. Two layouts share a place when they give it the same name; give a page that shows different things
    /// (a recipe) a name for each.
    public func ouroKeepsScroll(_ name: String? = nil, position: Binding<ScrollPosition>? = nil, file: StaticString = #fileID, line: UInt = #line, column: UInt = #column) -> some View {
        modifier(OuroKeepsScroll(name: name ?? "\(file):\(line):\(column)", position: position))
    }

    /// Marks a place in the scroll view around it for ``SwiftUICore/View/ouroKeepsScroll(_:position:file:line:column:)``: a
    /// step, a row or a section, by an ID that is the same in every layout.
    public func ouroScrollMark(_ id: some Hashable & Sendable) -> some View { modifier(OuroScrollMark(id: AnyHashable(id))) }

    /// Keeps the line a person is reading in a long text, when another layout shows that text in a scroll view with other
    /// things around it, or of another name. Put it on the text in each layout, with one name:
    ///
    /// ```swift
    /// Text(step.instructions).ouroKeepsLine("step.\(step.id)")
    /// ```
    ///
    /// A page that shows a step and its ingredients one above the other can become two panes, one for each. The page's own
    /// place goes to the pane that has its name (``SwiftUICore/View/ouroKeepsScroll(_:position:file:line:column:)``), and
    /// the line to the pane that has the text. Back on one page, it is where the person last scrolled of the two.
    ///
    /// The text must be inside a scroll view with `.ouroKeepsScroll`, and not in a lazy stack, which may not have built it.
    public func ouroKeepsLine(_ name: String) -> some View { modifier(OuroKeepsLine(name: name)) }

    /// Keeps the focused field focused when the layout is swapped, and on iPhone and iPad its caret where it was. Put it
    /// beside `.focused`:
    ///
    /// ```swift
    /// TextField("Note", text: $note).focused($focused).ouroKeepsFocus($focused)
    /// ```
    ///
    /// The field must be inside a ``SwiftUICore/View/ouroKeepsState()`` or an ``OuroFoldReader``. Fields that share one
    /// declaration, such as rows, each need a name: with two of one name on screen, neither is focused again.
    /// ``OuroTextField`` does this itself, by its label.
    public func ouroKeepsFocus(_ focus: FocusState<Bool>.Binding, _ name: String? = nil, file: StaticString = #fileID, line: UInt = #line, column: UInt = #column) -> some View {
        modifier(OuroKeepsFocus(focus: focus, idle: false, name: name ?? "\(file):\(line):\(column)"))
    }

    /// The same for a field with no `FocusState` of its own.
    public func ouroKeepsFocus(_ name: String? = nil, file: StaticString = #fileID, line: UInt = #line, column: UInt = #column) -> some View {
        modifier(OuroKeepsOwnFocus(name: name ?? "\(file):\(line):\(column)"))
    }

    /// The same for a page whose fields share one `FocusState`: put it once, on the page.
    public func ouroKeepsFocus<Field: Hashable>(_ focus: FocusState<Field?>.Binding, _ name: String? = nil, file: StaticString = #fileID, line: UInt = #line, column: UInt = #column) -> some View {
        modifier(OuroKeepsFocus(focus: focus, idle: nil, name: name ?? "\(file):\(line):\(column)"))
    }
}

// MARK: - Handing over

/// What the views on screen now leave for the ones that take their place when the layout is swapped.
final class OuroKeptPlaces {
    /// How long after a swap the new layout's views may still come: a sheet has to close and rise again.
    static let moment: Duration = .seconds(5)
    /// A field that lost the focus this recently lost it to the change of layout.
    static let lapse: Duration = .milliseconds(500)

    struct Focus {
        let name: String
        var value: AnyHashable
        let holder: ObjectIdentifier
        /// When the holder got it.
        let since: ContinuousClock.Instant
        /// When it was lost; nil while the field has it.
        var lost: ContinuousClock.Instant?
    }

    private(set) var focus: Focus?
    /// The field that had focus when the layout was swapped, until one has it again.
    private var returning: (focus: Focus, until: ContinuousClock.Instant)?
    /// How often the layout has changed. A new layout's views come on screen after a change, a new row's don't.
    private(set) var swaps = 0
    /// The last swap, and how often focus has been given back since they began to follow one another.
    private var lastSwap: ContinuousClock.Instant?
    private var givenBack = 0
    /// A keyboard makes a page shorter, which can change its layout, which takes the keyboard away, and so on without end.
    static let mostGivenBack = 4
    /// The fields on screen, by name.
    private var fields: [String: Set<ObjectIdentifier>] = [:]
    /// The caret or selection of the last field that ended editing, in UTF-16 units.
    var caret: NSRange?
    /// Until then, a field that begins editing is one put back: give it `caret`.
    var returnsCaretUntil: ContinuousClock.Instant?
    /// The field about to be given it. If the layout is swapped again first, `caret` stays as it was.
    private var caretGoesTo: ObjectIdentifier?
    private var seats: [String: OuroKeptSeat] = [:]
    /// Each scroll view's place, by its name.
    var scrolls: [String: OuroScrollPlace] = [:]

    /// The app gives its pages another layout now. Opening a Duo does so more than once, over some seconds: what is still
    /// on its way to the last layout goes on to this one.
    func swap(at now: ContinuousClock.Instant = .responsive) {
        swaps += 1
        OuroResponsiveTime.follow()
        for seat in seats.values where seat.holder != nil && (seat.dropped == nil || seat.isSwapping(now)) { seat.swapped = now }
        if lastSwap.map({ $0.duration(to: now) >= Self.moment }) ?? true { givenBack = 0 }
        lastSwap = now
        guard givenBack < Self.mostGivenBack else { return returning = nil }
        if let away = putAway, away.duration(to: now) >= Self.lapse { returning = nil }
        if let on = returning, now < on.until {
            returning = (focus.flatMap { $0.name == on.focus.name && $0.lost == nil ? $0 : nil } ?? on.focus, now + Self.moment)
            return
        }
        guard let focus, fields[focus.name, default: []].count < 2 else { return }
        // A keyboard may go just before the size changes; one the person put away earlier stays away.
        if focus.lost.map({ $0.duration(to: now) < Self.lapse }) ?? true { returning = (focus, now + Self.moment) }
    }

    /// Takes over `name` for a view that has just come. One in a page (``SwiftUICore/View/ouroKeptPage(_:)``) that the next
    /// layout doesn't show keeps the name until the page is left.
    func take(_ name: String, inAPage: Bool = false, at now: ContinuousClock.Instant = .responsive) -> OuroKeptLease {
        let seat = seats[name] ?? OuroKeptSeat()
        seats[name] = seat
        return OuroKeptLease(seat, inAPage: inAPage, at: now)
    }

    /// Forgets the places in a page that was left.
    func forget(scope: String) {
        scrolls = scrolls.filter { !$0.key.hasPrefix(scope) }
        seats = seats.filter { !$0.key.hasPrefix(scope) }
    }

    func field(_ name: String, _ holder: ObjectIdentifier, isShown: Bool, at now: ContinuousClock.Instant = .responsive) {
        if isShown { fields[name, default: []].insert(holder) } else { fields[name]?.remove(holder) }
        if fields[name]?.isEmpty == true { fields[name] = nil }
        settle(at: now)
    }

    /// When the person put away the keyboard of a field that got the focus back: one that goes on being there without it.
    /// A sheet on its way out can take the keyboard with it as it goes, but only in the first second.
    private var putAway: ContinuousClock.Instant? {
        guard let on = returning, let focus, focus.name == on.focus.name, focus.holder != on.focus.holder, let lost = focus.lost,
              focus.since.duration(to: lost) >= .seconds(1), fields[focus.name]?.contains(focus.holder) == true else { return nil }
        return lost
    }

    /// The new field has the focus for good a second after it is the last of its name: SwiftUI can build a page more than
    /// once, and the copy that got the focus may go.
    private func settle(at now: ContinuousClock.Instant) {
        guard let on = returning, let focus, focus.name == on.focus.name, focus.holder != on.focus.holder,
              fields[focus.name, default: []].subtracting([focus.holder]).isEmpty else { return }
        if focus.lost == nil { returning = (on.focus, min(on.until, now + .seconds(1))) } else if putAway != nil { returning = nil }
    }

    /// `value` is nil when the field lost its focus. A view that no longer holds the focus has no say: it is on its way out.
    func focusMoved(_ name: String, to value: AnyHashable?, holder: ObjectIdentifier, at now: ContinuousClock.Instant = .responsive) {
        if let value {
            let had = focus.flatMap { $0.name == name && $0.holder == holder ? $0 : nil }
            focus = Focus(name: name, value: value, holder: holder, since: had.flatMap { $0.lost == nil ? $0.since : nil } ?? now)
            if var on = returning, now < on.until, on.focus.name == name, on.focus.holder != holder {
                // One name can stand for a page's fields: the person may have gone on to the next.
                on.focus.value = value
                if had == nil { on.until = now + Self.moment }
                if had?.lost != nil || had == nil { givenBack += 1 }
                returning = on
                settle(at: now)
            } else {
                returning = nil
            }
        } else if focus?.holder == holder, focus?.name == name, focus?.lost == nil {
            OuroResponsiveTime.follow()
            focus?.lost = now
            settle(at: now)
        }
    }

    /// Whether a field that has just come may be the one that had focus when the layout was swapped.
    func mayReturn(_ name: String, at now: ContinuousClock.Instant = .responsive) -> Bool { returning.map { $0.focus.name == name && now < $0.until } ?? false }

    /// The value to focus, once the field that had it has gone and only one of its name is there.
    func focusToReturn(_ name: String, at now: ContinuousClock.Instant = .responsive) -> AnyHashable? {
        guard mayReturn(name, at: now), givenBack < Self.mostGivenBack, let focus = returning?.focus, let shown = fields[name], shown.count == 1, !shown.contains(focus.holder) else { return nil }
        return focus.value
    }
}

/// Time in which the app answers. The limits here tell a new layout from a page left and opened again, which takes a tap,
/// and a slow device can be seconds building a layout, answering none. So while a limit may be running, the main thread's
/// stalls count for a tenth of a second each. A device that stalls all the time has longer limits for it.
struct OuroResponsiveTime {
    static let longestStall: Duration = .milliseconds(100)
    /// Longer than this the app was suspended rather than busy, and all of it counts.
    static let suspended: Duration = .seconds(30)
    private static let shared = Mutex(OuroResponsiveTime(at: .now))

    private var real: ContinuousClock.Instant
    private var counted: ContinuousClock.Instant
    /// When every limit will have run out; nil once they have.
    private(set) var until: ContinuousClock.Instant?

    init(at now: ContinuousClock.Instant) { (real, counted) = (now, now) }

    func now(at now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        let since = real.duration(to: now)
        return counted + (until == nil || since > Self.suspended ? since : min(since, Self.longestStall))
    }

    mutating func tick(at now: ContinuousClock.Instant) {
        (counted, real) = (self.now(at: now), now)
        if let until, counted >= until { self.until = nil }
    }

    /// Whether it was following already.
    mutating func follow(from now: ContinuousClock.Instant) -> Bool {
        let wasFollowing = until != nil
        (counted, real) = (self.now(at: now), now)
        until = counted + OuroScrollKeeper.patience + OuroKeptPlaces.moment
        return wasFollowing
    }

    static var now: ContinuousClock.Instant { shared.withLock { $0.now(at: .now) } }

    /// Call as a limit starts.
    static func follow() {
        guard !shared.withLock({ $0.follow(from: .now) }) else { return }
        Task { @MainActor in
            while shared.withLock({ $0.until }) != nil {
                try? await Task.sleep(for: .milliseconds(50))
                shared.withLock { $0.tick(at: .now) }
            }
        }
    }
}

extension ContinuousClock.Instant {
    static var responsive: Self { OuroResponsiveTime.now }
}

/// Who has a name now, and what became of them.
private final class OuroKeptSeat {
    var holder: ObjectIdentifier?
    /// This visit's views that are on screen. SwiftUI can build a page twice, show the first and drop the second, which
    /// had the name. The first has it again then, or once it appears.
    var onScreen: [ObjectIdentifier] = []
    /// Counts the times the page was opened: each has its own state.
    var visit = 0
    /// When the view was last on screen; nil while it is.
    var hidden: ContinuousClock.Instant?
    /// Went off screen with the layout, so the person didn't close it.
    var hiddenByASwap = false
    /// When SwiftUI dropped the view's state, which for a page that was left can be as late as its next update.
    var dropped: ContinuousClock.Instant?
    /// When the layout was last swapped with the view there, until another takes its place.
    var swapped: ContinuousClock.Instant?
    /// Dropped with the layout while under another page, or as a pane of a page that the next layout shows without it:
    /// built again when the person goes back to it.
    var wentInASwap = false

    func isSwapping(_ now: ContinuousClock.Instant) -> Bool { swapped.map { $0.duration(to: now) < OuroKeptPlaces.moment } ?? false }
}

/// One view's hold on a name, until another view takes it; it can come back.
final class OuroKeptLease {
    private let seat: OuroKeptSeat
    /// Whether the view takes the place of one in the layout before.
    let replaces: Bool
    let visit: Int
    /// Run once the view that has the name has gone, outside a swap, with no other of its page on screen.
    var whenLeft: () -> Void = {}
    private let inAPage: Bool
    private var isDropped = false
    var isCurrent: Bool { seat.holder == ObjectIdentifier(self) }
    var isShown: Bool { isCurrent && seat.hidden == nil }

    fileprivate init(_ seat: OuroKeptSeat, inAPage: Bool, at now: ContinuousClock.Instant) {
        self.seat = seat
        self.inAPage = inAPage
        replaces = seat.isSwapping(now) || seat.wentInASwap
        if !replaces { seat.visit += 1 }
        visit = seat.visit
        seat.hiddenByASwap = false
        // Under another page it stays hidden, until it appears.
        if !replaces { (seat.hidden, seat.onScreen) = (nil, []) }
        // SwiftUI may build a page twice as it changes the layout, so not nil at once.
        let last = seat.wentInASwap ? now : seat.swapped ?? now
        seat.swapped = replaces ? min(last, now - OuroKeptPlaces.moment + .seconds(1)) : nil
        seat.dropped = nil
        seat.wentInASwap = false
        seat.holder = ObjectIdentifier(self)
    }

    func shows(_ shows: Bool, at now: ContinuousClock.Instant = .responsive) {
        guard seat.visit == visit else { return }
        let me = ObjectIdentifier(self)
        seat.onScreen.removeAll { $0 == me }
        if shows {
            seat.onScreen.append(me)
            if seat.dropped != nil { giveName(to: me) }
        }
        guard isCurrent else { return }
        if shows {
            (seat.hidden, seat.hiddenByASwap) = (nil, false)
        } else if seat.hidden == nil {
            seat.hidden = now
            // A layout takes it at once; a person needs longer to close it.
            seat.hiddenByASwap = seat.swapped.map { $0.duration(to: now) < .seconds(1) } ?? false
        }
    }

    private func giveName(to view: ObjectIdentifier) {
        (seat.holder, seat.hidden, seat.hiddenByASwap, seat.dropped, seat.wentInASwap) = (view, nil, false, nil, false)
    }

    func drop(at now: ContinuousClock.Instant = .responsive) {
        guard !isDropped else { return }
        isDropped = true
        let inASwap = seat.isSwapping(now)
        shows(false, at: now)
        if isCurrent {
            if let other = seat.onScreen.last { return giveName(to: other) }
            seat.dropped = now
            let wasUnder = inASwap && seat.hidden.flatMap { hidden in seat.swapped.map { hidden < $0 } } == true
            seat.wentInASwap = wasUnder || (inAPage && seat.hiddenByASwap)
        }
        if isCurrent ? !inASwap : seat.visit != visit { whenLeft() }
    }

    deinit { drop() }
}

private struct OuroKeptPage: ViewModifier {
    let id: String
    @Environment(\.ouroKeptStates) private var states
    @Environment(\.ouroKeptScope) private var outer
    @State private var hold = Hold()

    /// Read so that a swap is noted (`OuroNotesLayout`) before this page is drawn in it.
    @Environment(\.ouroNotedLayout) private var layout

    /// Taken as the page is first drawn, before anything inside reads what it kept.
    private final class Hold {
        private var name: String?
        private var scope = ""
        private(set) var lease: OuroKeptLease?

        func take(_ name: String, in states: OuroKeptStates?) -> String {
            guard let states else { return "\(name)/" }
            guard self.name != name else { return scope }
            lease?.drop()
            let lease = states.places.take(name)
            let scope = "\(name)#\(lease.visit)/"
            lease.whenLeft = { states.forget(scope: scope) }
            (self.name, self.scope, self.lease) = (name, scope, lease)
            return scope
        }
    }

    func body(content: Content) -> some View {
        let _ = layout
        let scope = hold.take(outer + id, in: states)
        content
            .environment(\.ouroKeptScope, scope)
            .onAppear { hold.lease?.shows(true) }
            .onDisappear { hold.lease?.shows(false) }
    }
}

/// Tells the kept places when what the app chooses its layout by changes, before anything inside is laid out anew.
struct OuroNotesLayout: ViewModifier {
    let layout: AnyHashable
    let places: OuroKeptPlaces?
    @State private var last = Last()

    private final class Last { var layout: AnyHashable? }

    init(layout: AnyHashable, places: OuroKeptPlaces?) {
        self.layout = layout
        self.places = places
    }

    private func note() {
        if let before = last.layout, before != layout { places?.swap() }
        last.layout = layout
    }

    func body(content: Content) -> some View {
        let _ = note()
        content.environment(\.ouroNotedLayout, layout)
    }
}

// MARK: - The scroll place

/// A place on a page that holds when the page is laid out again: how far it is from one mark to the next.
struct OuroScrollPlace: Equatable {
    /// The last mark at or above the place; nil above the first one.
    var mark: AnyHashable?
    /// How far from that mark (or the page's top) to the next (or the page's end), 0 to 1.
    var toNext: CGFloat
    /// How far down the whole page, for a layout that hasn't built the mark (a lazy stack).
    var overall: CGFloat
    /// The field being typed in, when all of it was on screen: it stays in view.
    var field: String?
    /// The text being read (``SwiftUICore/View/ouroKeepsLine(_:)``), and how much of it is above the place: 0 before its
    /// first line, 1 past its last. A page that has the text goes by it, and a pane that hasn't by the mark.
    var line: Line?
    /// When the person last scrolled; a layout that takes the place over takes this too.
    var scrolled: ContinuousClock.Instant?

    struct Line: Equatable {
        var text: String
        var read: CGFloat
        var isInside: Bool { read > 0 && read < 1 }
    }

    /// Where a page's top, end, marks and texts are, in one coordinate space.
    struct Page: Equatable {
        var top: CGFloat
        var end: CGFloat
        var marks: [AnyHashable: CGFloat] = [:]
        var texts: [String: ClosedRange<CGFloat>] = [:]

        func line(of name: String, at y: CGFloat) -> Line? {
            guard let text = texts[name] else { return nil }
            if text.lowerBound >= y - 0.5 { return Line(text: name, read: 0) }
            if text.upperBound <= y { return Line(text: name, read: 1) }
            return Line(text: name, read: (y - text.lowerBound) / (text.upperBound - text.lowerBound))
        }

        fileprivate func next(after y: CGFloat) -> CGFloat { marks.values.filter { $0 > y }.min() ?? max(end, y) }
    }

    init(mark: AnyHashable? = nil, toNext: CGFloat, overall: CGFloat) {
        self.mark = mark
        self.toNext = toNext
        self.overall = overall
    }

    /// The place at `line`.
    init(at line: CGFloat, on page: Page) {
        // Half a point: a mark scrolled exactly to the top is the place, whatever the rounding.
        let above = page.marks.filter { $0.value <= line + 0.5 }.max { $0.value < $1.value }
        let start = above?.value ?? page.top
        let next = page.next(after: max(start, line))
        func part(_ from: CGFloat, _ to: CGFloat) -> CGFloat { to > from ? min(1, max(0, (line - from) / (to - from))) : 0 }
        self.init(mark: above?.key, toNext: part(start, next), overall: part(page.top, page.end))
        self.line = page.texts.keys.sorted().lazy.compactMap { page.line(of: $0, at: line) }.first(where: \.isInside)
    }

    /// Where this place is on `page`.
    func y(on page: Page) -> CGFloat {
        if let line {
            if let text = page.texts[line.text] {
                return line.read > 0 ? text.lowerBound + line.read * (text.upperBound - text.lowerBound) : page.top
            }
            // Another pane has the text, and nothing here was reached.
            if mark == nil { return page.top }
        }
        guard let mark else { return page.top + toNext * (page.next(after: page.top) - page.top) }
        guard let start = page.marks[mark] else { return page.top + overall * (page.end - page.top) }
        return start + toNext * (page.next(after: start) - start)
    }
}

/// Follows one scroll view: saves its place as it scrolls, and goes back to it in a new layout or at a new width.
@MainActor final class OuroScrollKeeper {
    /// Scrolls the view so its content is moved up by this much.
    var scroll: (CGFloat) -> Void = { _ in }
    private var lease: OuroKeptLease?
    private var isShown = false
    private var save: (OuroScrollPlace) -> Void = { _ in }
    private var place: OuroScrollPlace?
    /// Everything moves as it scrolls. For the page, 0 is the top of what a person sees; for its fields and marks, the scroll view's own (`space`).
    private var page: OuroScrollPlace.Page?
    /// What covers the scroll view: its bars and margins, and the part of them that `space` already leaves out.
    private var insets = EdgeInsets()
    private var safeArea = EdgeInsets()
    private var fields: [ObjectIdentifier: Field] = [:]
    private var typedIn: (field: ObjectIdentifier, lost: ContinuousClock.Instant?)?
    private var marks: [AnyHashable: CGFloat] = [:]
    /// The texts in the scroll view that keep their line, by name. Each has a seat of its own in `places`, because the
    /// scroll view it was in before can have another name.
    private var texts: [String: ClosedRange<CGFloat>] = [:]
    private var textLeases: [String: OuroKeptLease] = [:]
    /// The line of each text where the person last stayed to read. Scrolling through the rest of a text to the rows below
    /// it isn't reading it.
    private var linesRead: [String: OuroScrollPlace] = [:]
    /// The scroll view went on to show something else, such as the next step.
    private var hasGoneOn = false
    private var places: OuroKeptPlaces?
    private var inAPage = false
    /// When the person last scrolled this view, and where the page was then.
    private var scrolled: ContinuousClock.Instant?
    private var rested: (top: CGFloat, length: CGFloat, width: CGFloat?)?
    private var widths: [Source: CGFloat] = [:]
    private var returnsUntil: ContinuousClock.Instant?
    /// It went back to its place, and the person hasn't scrolled it since.
    private var isRestored = false
    private var isAtEnd = false
    /// How far it is pulled past its top (negative) or its end, to spring back.
    private var pulled: CGFloat = 0
    /// The page's length when its place was past its end: until it grows, there is nowhere further to go.
    private var tooShort: CGFloat?
    private var isFollowing = false
    /// How far back up from the place (`from`, on the page) the field was, once the page was there. Not worked out before: a
    /// field in a pinned header stays where it is, and going back up for that one would undo the place.
    private var back: (from: CGFloat, by: CGFloat)?
    /// Once for each new width: in a lazy stack, going up can take away the mark the place is measured from.
    private var mayGoBack = true

    enum Source: Hashable { case page, mark, text(String) }

    /// Where a field is, and how much of the scroll view shows, between the bars and above the keyboard.
    struct Field: Equatable {
        var name: String
        var top, end, room: CGFloat
        /// The top of the innermost scroll view it is in: this one, or one on the page.
        var inner: CGFloat
        var shows: Bool { top >= -1 && end <= room + 1 }
        /// Above what shows, and there if the page scrolls back up: one in a scroll view of its own may be hidden by that.
        var isAbove: Bool { top < -1 && end < room && abs(inner) <= 1 }

        func under(_ top: CGFloat, over bottom: CGFloat) -> Field { .init(name: name, top: self.top - top, end: end - top, room: room - top - bottom, inner: inner - top) }
    }

    /// The name of the scroll view's coordinate space.
    var space: ObjectIdentifier { .init(self) }
    /// How long a page may take to grow long enough for its place, unless the person scrolls first.
    nonisolated static let patience: Duration = .seconds(10)
    /// How long a page rests at a line the person reads: longer than between two swipes.
    var reading: Duration = .seconds(2)

    func hold(_ name: String, inAPage: Bool, in places: OuroKeptPlaces) {
        hasGoneOn = lease != nil
        lease?.drop()
        let lease = places.take(name, inAPage: inAPage)
        if isShown { lease.shows(true) }
        self.lease = lease
        // Another page may have shown this as the layout changed, such as the preview of the next step. Going on to it is a
        // new visit all the same.
        place = lease.replaces && !hasGoneOn ? places.scrolls[name] : nil
        save = { places.scrolls[name] = $0 }
        (returnsUntil, isRestored) = (nil, false)
        if place != nil { goBack() }
        (self.places, self.inAPage) = (places, inAPage)
        // A scroll view that goes on to show something else is a new visit to its texts too.
        (textLeases, linesRead) = ([:], [:])
        (scrolled, rested) = (nil, nil)
        follow()
    }

    private func goBack() {
        returnsUntil = .responsive + Self.patience
        (back, mayGoBack, isRestored) = (nil, true, true)
    }

    func pageMoved(top: CGFloat, end: CGFloat, insets: EdgeInsets, width: CGFloat, isAtEnd: Bool, pulled: CGFloat = 0) {
        self.insets = insets
        self.isAtEnd = isAtEnd
        self.pulled = pulled
        page = .init(top: top, end: end)
        measured(width, by: .page)
    }

    func safeAreaMoved(_ insets: EdgeInsets) {
        safeArea = insets
        follow()
    }

    func markMoved(_ id: AnyHashable, to y: CGFloat, width: CGFloat) {
        marks[id] = y
        measured(width, by: .mark)
    }

    func markGone(_ id: AnyHashable) { marks[id] = nil }

    func textMoved(_ name: String, to text: ClosedRange<CGFloat>, width: CGFloat) {
        texts[name] = text
        measured(width, by: .text(name))
    }

    /// Off screen, which it can also be under another page: it keeps its seat until the scroll view goes.
    func textGone(_ name: String) {
        texts[name] = nil
        textLeases[name]?.shows(false)
    }

    func fieldMoved(_ holder: ObjectIdentifier, to field: Field) {
        fields[holder] = field
        follow()
    }

    func fieldGone(_ holder: ObjectIdentifier) { fields[holder] = nil }

    /// A field loses the focus as its layout goes, or as the keyboard falls just before, so it still counts for half a second.
    func fieldFocused(_ holder: ObjectIdentifier, _ isFocused: Bool, at now: ContinuousClock.Instant = .responsive) {
        if isFocused {
            typedIn = (holder, nil)
            follow()
        } else if typedIn?.field == holder, typedIn?.lost == nil {
            OuroResponsiveTime.follow()
            typedIn?.lost = now
            Task {
                while let lost = typedIn?.lost, lost.duration(to: .responsive) < OuroKeptPlaces.lapse { try? await Task.sleep(for: .milliseconds(50)) }
                guard typedIn?.lost != nil else { return }
                typedIn = nil
                follow()
            }
        }
    }

    /// What covers `space` itself, such as a margin that makes room for something floating over the page.
    private var covered: (top: CGFloat, bottom: CGFloat) { (insets.top - safeArea.top, insets.bottom - safeArea.bottom) }

    private func named(_ name: String?) -> Field? {
        let all = fields.values.filter { $0.name == name }
        return all.count == 1 ? all[0].under(covered.top, over: covered.bottom) : nil
    }

    /// How much further to scroll than `off` for the field that was being typed in to show, without hiding its top.
    private func further(than off: CGFloat, for name: String?) -> CGFloat {
        guard let field = named(name) else { return 0 }
        return max(0, min(field.end - off - field.room, field.top - off))
    }

    func shows(_ shows: Bool) {
        isShown = shows
        lease?.shows(shows)
        for (name, lease) in textLeases where texts[name] != nil { lease.shows(shows) }
    }

    /// Takes over the texts that have come, and goes to the line of one read since the page's own place was left.
    private func takeTexts() {
        guard let places else { return }
        for name in texts.keys {
            if let lease = textLeases[name] {
                if isShown, !lease.isShown { lease.shows(true) }
                continue
            }
            let lease = places.take(name, inAPage: inAPage)
            if isShown { lease.shows(true) }
            textLeases[name] = lease
            guard lease.replaces else {
                places.scrolls[name] = nil
                continue
            }
            // A new visit starts at the top of the text, here and in the next layout.
            guard !hasGoneOn else {
                var top = OuroScrollPlace(toNext: 0, overall: 0)
                (top.line, top.scrolled) = (.init(text: name, read: 0), .now)
                places.scrolls[name] = top
                continue
            }
            guard scrolled == nil, let read = places.scrolls[name], reads(read, before: place) else { continue }
            // The mark stays, for the pane that shows the rows when there are two again.
            var next = place ?? read
            (next.line, next.scrolled) = (read.line, read.scrolled)
            place = next
            goBack()
        }
    }

    /// Whether a text's place goes before the page's own: the person scrolled there since. Of several texts left by one
    /// scroll, the one they were in does.
    private func reads(_ text: OuroScrollPlace, before place: OuroScrollPlace?) -> Bool {
        guard let when = text.scrolled else { return false }
        guard let own = place?.scrolled else { return true }
        return own < when || own == when && text.line?.isInside == true && place?.line?.isInside == false
    }

    /// Where the page rests: a pull past its top or end springs back.
    private func resting(_ page: OuroScrollPlace.Page) -> (top: CGFloat, length: CGFloat, width: CGFloat?) {
        (page.top + pulled, page.end - page.top, widths[.page])
    }

    /// Whether the page has moved under the screen while it stayed as it was, which only scrolling does.
    private func noteScrolling(_ page: OuroScrollPlace.Page) {
        let now = resting(page)
        if let rested, abs(rested.length - now.length) <= 1, rested.width == now.width {
            guard abs(rested.top - now.top) > 1 else { return }
            // Before this scroll is saved: where the texts were until now.
            if scrolled.map({ $0.duration(to: .now) >= reading }) ?? true {
                for name in textLeases.keys { linesRead[name] = places?.scrolls[name] }
            }
            scrolled = .now
            isRestored = false
        }
        rested = now
    }

    func personScrolls() { returnsUntil = nil }

    /// At a new width the text wraps anew under an offset that stays: go back to the place rather than save where it slid to.
    private func measured(_ width: CGFloat, by source: Source) {
        if let last = widths.updateValue(width, forKey: source), last != width, let place, place.overall > 0 || place.field != nil || (place.line?.read ?? 0) > 0 {
            OuroResponsiveTime.follow()
            goBack()
        }
        follow()
    }

    /// Once for all that moved in this frame: every mark does on each one.
    private func follow() {
        guard !isFollowing else { return }
        isFollowing = true
        Task {
            isFollowing = false
            followNow()
        }
    }

    private func followNow() {
        guard var page, let lease else { return }
        page.marks = marks.mapValues { [top = covered.top] in $0 - top }
        page.texts = texts.mapValues { [top = covered.top] in ($0.lowerBound - top)...($0.upperBound - top) }
        takeTexts()
        if let until = returnsUntil, let place, .responsive < until {
            rested = resting(page)
            var off = place.y(on: page)
            let from = off - page.top
            if let back, abs(back.from - from) > 1 { self.back = nil }
            off += back?.by ?? further(than: off, for: place.field)
            let length = page.end - page.top
            if abs(off) <= 1, mayGoBack, let field = named(place.field), field.isAbove {
                (back, mayGoBack) = ((from, field.top), false)
                follow()
            } else if abs(off) <= 1 {
                // There. What is still settling moves it for a moment more.
                returnsUntil = min(until, .responsive + .seconds(1))
            } else if off > 0, isAtEnd {
                tooShort = length
            } else if tooShort == length {
                // At the end of a page that hasn't grown, and scrolled back up from there: not by this.
                returnsUntil = nil
            } else {
                tooShort = nil
                scroll(off - page.top)
            }
        } else if lease.isShown {
            (returnsUntil, back, mayGoBack) = (nil, nil, true)
            noteScrolling(page)
            var now = OuroScrollPlace(at: 0, on: page)
            now.scrolled = scrolled ?? place?.scrolled
            // Until the person scrolls again, they are still at the line it went back to, or at none: this pane may show
            // only the line or only the mark, be too short to scroll to it, or have come to rest beside a text.
            if isRestored, let place {
                if place.line == nil {
                    now.line = nil
                } else {
                    now = place
                    now.field = nil
                }
            }
            if let field = named(typedIn.flatMap { fields[$0.field]?.name }), field.shows { now.field = field.name }
            place = now
            save(now)
            // A pane that shows the whole text can't scroll to the line, and leaves it as it was.
            guard scrolled != nil, !isRestored else { return }
            for (name, lease) in textLeases where lease.isShown && page.texts[name] != nil {
                let line = page.line(of: name, at: 0)
                // At the rows below the text: a pane of its own opens at the line that was read, not at the text's end.
                if line?.read == 1, !page.marks.isEmpty {
                    places?.scrolls[name] = linesRead[name]
                    continue
                }
                var read = now
                (read.mark, read.toNext, read.line) = (nil, 0, line)
                places?.scrolls[name] = read
            }
        }
    }
}

private struct OuroKeepsScroll: ViewModifier {
    let name: String
    let position: Binding<ScrollPosition>?
    @Environment(\.ouroKeptStates) private var states
    @Environment(\.ouroKeptScope) private var scope
    @State private var keeper = OuroScrollKeeper()
    /// Where nothing around the view keeps state, the place is still kept at a new width.
    @State private var own = OuroKeptPlaces()
    @State private var ownPosition = ScrollPosition()

    private struct Extent: Equatable { var top, end, width: CGFloat; var insets: EdgeInsets; var isAtEnd: Bool; var pulled: CGFloat }

    func body(content: Content) -> some View {
        content
            .environment(\.ouroScrollKeeper, keeper)
            .coordinateSpace(.named(keeper.space))
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { keeper.safeAreaMoved($0) }
            .scrollPosition(position ?? $ownPosition)
            .onScrollGeometryChange(for: Extent.self) {
                let top = -$0.contentOffset.y - $0.contentInsets.top
                let first = -$0.contentInsets.top
                let last = max(first, $0.contentSize.height + $0.contentInsets.bottom - $0.visibleRect.height)
                return Extent(top: top, end: top + $0.contentSize.height, width: $0.containerSize.width, insets: $0.contentInsets,
                              isAtEnd: $0.visibleRect.maxY >= $0.contentSize.height + $0.contentInsets.bottom - 1,
                              pulled: $0.contentOffset.y - min(last, max(first, $0.contentOffset.y)))
            } action: { _, now in
                keeper.pageMoved(top: now.top, end: now.end, insets: now.insets, width: now.width, isAtEnd: now.isAtEnd, pulled: now.pulled)
            }
            .onScrollPhaseChange { _, phase in if phase == .tracking || phase == .interacting { keeper.personScrolls() } }
            .onChange(of: scope + name, initial: true) { _, key in
                let position = position ?? $ownPosition
                keeper.scroll = { position.wrappedValue.scrollTo(y: $0) }
                keeper.hold(key, inAPage: !scope.isEmpty, in: states?.places ?? own)
            }
            .onAppear { keeper.shows(true) }
            .onDisappear { keeper.shows(false) }
    }
}

private struct OuroScrollMark: ViewModifier {
    let id: AnyHashable
    @Environment(\.ouroScrollKeeper) private var keeper

    private struct Spot: Equatable { var y, width: CGFloat }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Spot?.self) { [space = keeper?.space] proxy in
                // The scroll view's bounds in this view's own space; none in a sheet the page opened.
                space.flatMap { proxy.bounds(of: .named($0)) }.map { Spot(y: -$0.minY, width: $0.width) }
            } action: { spot in
                if let spot { keeper?.markMoved(id, to: spot.y, width: spot.width) }
            }
            .onDisappear { keeper?.markGone(id) }
    }
}

private struct OuroKeepsLine: ViewModifier {
    let name: String
    @Environment(\.ouroScrollKeeper) private var keeper
    @Environment(\.ouroKeptScope) private var scope
    @State private var last = Last()

    private struct Spot: Equatable { var top, end, width: CGFloat }
    private final class Last { var spot: Spot? }

    /// Apart from the names of scroll views.
    private var key: String { "\(scope)line/\(name)" }

    private func tell() {
        if let spot = last.spot { keeper?.textMoved(key, to: spot.top...max(spot.top, spot.end), width: spot.width) }
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Spot?.self) { [space = keeper?.space] proxy in
                space.flatMap { proxy.bounds(of: .named($0)) }.map { Spot(top: -$0.minY, end: proxy.size.height - $0.minY, width: proxy.size.width) }
            } action: { spot in
                last.spot = spot
                tell()
            }
            .onChange(of: key) { before, _ in
                keeper?.textGone(before)
                tell()
            }
            .onAppear { tell() }
            .onDisappear { keeper?.textGone(key) }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var ouroScrollKeeper: OuroScrollKeeper? = nil
    @Entry fileprivate var ouroNotedLayout: AnyHashable? = nil
}

// MARK: - The focused field

private struct OuroKeepsFocus<Value: Hashable>: ViewModifier {
    @FocusState<Value>.Binding var focus: Value
    let idle: Value
    let name: String
    @Environment(\.ouroKeptStates) private var states
    @Environment(\.ouroKeptScope) private var scope
    @Environment(\.ouroScrollKeeper) private var keeper
    @State private var holder = Holder()

    private final class Holder { var spot: OuroScrollKeeper.Field? }

    init(focus: FocusState<Value>.Binding, idle: Value, name: String) {
        _focus = focus
        self.idle = idle
        self.name = name
    }

    private func moved(to value: Value) {
        keeper?.fieldFocused(ObjectIdentifier(holder), value != idle)
        states?.places.focusMoved(scope + name, to: value == idle ? nil : AnyHashable(value), holder: ObjectIdentifier(holder))
    }

    /// Not for a page whose fields share one focus: which of them has it is not known.
    private func tellKeeper() {
        if Value.self == Bool.self, let spot = holder.spot { keeper?.fieldMoved(ObjectIdentifier(holder), to: spot) }
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: OuroScrollKeeper.Field?.self) { [space = keeper?.space, name] proxy in
                space.flatMap { proxy.bounds(of: .named($0)) }.map {
                    .init(name: name, top: -$0.minY, end: proxy.size.height - $0.minY, room: $0.height, inner: (proxy.bounds(of: .scrollView)?.minY ?? $0.minY) - $0.minY)
                }
            } action: { spot in
                holder.spot = spot
                tellKeeper()
            }
            .onChange(of: focus) { _, now in moved(to: now) }
            .onAppear {
                tellKeeper()
                states?.places.field(scope + name, ObjectIdentifier(holder), isShown: true)
            }
            .onDisappear {
                moved(to: idle)
                keeper?.fieldGone(ObjectIdentifier(holder))
                states?.places.field(scope + name, ObjectIdentifier(holder), isShown: false)
            }
            .task {
                guard let places = states?.places else { return }
                // The field that had focus has to go first, and this one takes it only once it is in a window, which a
                // sheet's isn't until it has risen.
                while places.mayReturn(scope + name), !Task.isCancelled {
                    if let value = places.focusToReturn(scope + name)?.base as? Value, focus != value {
                        // On a Duo being shut, the field began editing 1.6 seconds after this.
                        places.returnsCaretUntil = .responsive + OuroKeptPlaces.moment
                        focus = value
                    }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
    }
}

private struct OuroKeepsOwnFocus: ViewModifier {
    let name: String
    @FocusState private var focused: Bool

    func body(content: Content) -> some View { content.focused($focused).ouroKeepsFocus($focused, name) }
}

extension View {
    /// Remembers the caret of the field that ends editing, and gives it to the one that takes its place.
    @ViewBuilder func ouroKeepsCaret(_ places: OuroKeptPlaces) -> some View {
        #if os(iOS) || os(visionOS)
        let center = NotificationCenter.default
        self
            .onReceive(center.publisher(for: UITextField.textDidEndEditingNotification)) { places.ended($0.object) }
            .onReceive(center.publisher(for: UITextView.textDidEndEditingNotification)) { places.ended($0.object) }
            .onReceive(center.publisher(for: UITextField.textDidBeginEditingNotification)) { places.began($0.object) }
            .onReceive(center.publisher(for: UITextView.textDidBeginEditingNotification)) { places.began($0.object) }
        #else
        self
        #endif
    }
}

#if os(iOS) || os(visionOS)
extension OuroKeptPlaces {
    @MainActor func ended(_ field: Any?) {
        guard let field = field as? any UITextInput, caretGoesTo != ObjectIdentifier(field), let range = field.selectedTextRange else { return }
        caret = NSRange(location: field.offset(from: field.beginningOfDocument, to: range.start), length: field.offset(from: range.start, to: range.end))
    }

    @MainActor func began(_ field: Any?) {
        guard let until = returnsCaretUntil, .responsive < until, let caret, let field = field as? any UITextInput else { return }
        returnsCaretUntil = nil
        caretGoesTo = ObjectIdentifier(field)
        // SwiftUI puts the caret at the end as the field begins; this comes after.
        Task { @MainActor in
            caretGoesTo = nil
            guard let start = field.position(from: field.beginningOfDocument, offset: caret.location),
                  let end = field.position(from: start, offset: caret.length) else { return }
            field.selectedTextRange = field.textRange(from: start, to: end)
        }
    }
}
#endif
