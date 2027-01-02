import SwiftUI
import os

/// One `.ouroSheet` that is open while the fold reader around it reads a book. A system sheet is centred on the
/// whole screen, across the fold, and cannot be moved to one side; so in a book the fold reader draws the sheet
/// itself, on the page that opened it (``OuroSheetMetrics/bookPage(_:presenter:)``).
@MainActor @Observable final class OuroBookSheetItem: Identifiable {
    /// The sheet's header, body and actions, for a page this many points tall.
    @ObservationIgnored var make: @MainActor (CGFloat) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Closes the sheet, for the way a person did it, or nil when the app did.
    @ObservationIgnored var close: @MainActor (OuroSheetCloseReason?) -> Void = { _ in }
    /// What is around the view the sheet is attached to, which the sheet is given too, as a system sheet is.
    @ObservationIgnored let around = OSAllocatedUnfairLock(uncheckedState: EnvironmentValues())
    /// Whether the sheet's owner is on a book's page now. A class holds it so that a closure SwiftUI kept from an
    /// earlier draw (a system sheet's binding, as that sheet is withdrawn for the page) reads what is true now.
    @ObservationIgnored var onPage = false
    /// Whether the view that owns the sheet has gone, its layout swapped for another. The system then takes its sheet
    /// away, which is not the person closing it: the same sheet in the new layout stays open.
    @ObservationIgnored var gone = false
    /// How the person closed the sheet, when the kit's own button or key did it.
    @ObservationIgnored var reason: OuroSheetCloseReason?
    /// Whether the system's sheet is on its way out, and whether a finger was pulling it as it left. False again if it
    /// comes back, as when a pull is let go early.
    @ObservationIgnored fileprivate var leaving = false
    @ObservationIgnored fileprivate var pulled = false
    /// What the system said as it took its sheet away: nothing yet, that it did, or that the sheet was leaving already.
    @ObservationIgnored private var systemClose: (asked: Bool, wasLeaving: Bool) = (false, false)

    /// The system tells SwiftUI the sheet is closed. An app's own `dismiss()` says so too, but that is what
    /// makes the sheet leave, so it isn't leaving yet. Unless a person is pulling it away at that moment: then their finger
    /// still holds it, or it is springing back, where their own pull closes it only once they let go.
    func systemCloses() {
        #if os(iOS)
        systemClose = (true, leaving && system?.isHeldOrSpringingBack != true)
        #else
        systemClose = (true, leaving)
        #endif
        #if os(macOS)
        // AppKit closes a sheet for Escape itself, before any button hears the key, when a field in it has focus.
        if reason == nil, OuroEscapeKey.isPressed { reason = .escape }
        OuroEscapeKey.answer()
        #endif
    }

    /// How the person closed it: nil when the app did.
    private var closeReason: OuroSheetCloseReason? {
        if let reason { return reason }
        guard systemClose.asked, systemClose.wasLeaving else { return nil }
        return pulled ? .drag : .outsidePress
    }

    /// ``closeReason``, once.
    func takeReason() -> OuroSheetCloseReason? {
        defer { forgetReason() }
        return closeReason
    }

    func forgetReason() {
        reason = nil
        systemClose = (false, false)
    }

    /// Whether another layout has the sheet open now.
    @ObservationIgnored var replaced = false
    /// The same sheet in the layout that has it open now, once that is another. Held, so that the way to the last
    /// layout isn't lost when one between went quickly; the last has none, so it never comes round.
    @ObservationIgnored var next: OuroBookSheetItem?
    /// Whether the sheet has been open here and nobody has been told that it closed.
    @ObservationIgnored private var owesDismissal = false
    /// Whether the sheet has not been closed here since it was opened here.
    @ObservationIgnored private var isOpen = false
    /// What the sheet's owner says now, even once it is on its way out and hears of no change.
    @ObservationIgnored var isPresented: @MainActor () -> Bool = { true }
    /// The sheet last open in the same scope, until the update that opened this one is over.
    @ObservationIgnored private var last: OuroBookSheetItem?
    /// The sheet last open in the same scope, for as long as its view is there: a layout that is fading out can come back.
    @ObservationIgnored private weak var before: OuroBookSheetItem?
    /// Where layout changes are noted, and how often there had been one when the view that owns the sheet came on screen.
    @ObservationIgnored private weak var places: OuroKeptPlaces?
    @ObservationIgnored private var layout = 0
    /// The change of layout that view came with, or nil when it was loaded into one.
    @ObservationIgnored private var cameWithLayout: ContinuousClock.Instant?
    /// When the sheet was opened here. ``follows(_:)`` is asked a turn later, which on a busy phone can be seconds.
    @ObservationIgnored private var opened: ContinuousClock.Instant?
    /// Whether the sheet was already open in the layout before, whose report this one makes.
    @ObservationIgnored private var inherited = false
    /// Whether the sheet has been on a book's page since it was opened here.
    @ObservationIgnored private var wasOnPage = false
    #if os(iOS)
    /// Whether this layout's own system sheet has started to rise since the sheet was opened here.
    @ObservationIgnored fileprivate var rose = false
    @ObservationIgnored fileprivate weak var system: OuroSystemSheet.Controller?
    /// Whether the system sheet is up, from when it starts to rise until it has gone.
    fileprivate var up = false
    /// The sheet of the layout before, which was still rising or leaving when this one was due.
    fileprivate var ahead: OuroBookSheetItem?
    /// Goes up as the system sheet joins its window, when its heights are known, and each time it is given new ones.
    fileprivate var seated = 0
    #endif

    /// Whether the sheet is open here and knows which layout had it before.
    private var isPlaced = false

    /// Whether to hold this layout's system sheet back in a draw that comes before ``opens(after:)``: `held` is the sheet
    /// last open in the same scope. Asked for a second sheet in that one draw, iOS may close the first (#741).
    func waitsUnplaced(behind held: OuroBookSheetItem?) -> Bool {
        #if os(iOS)
        guard !isPlaced, let held, held !== self else { return false }
        return held.up || held.waits
        #else
        false
        #endif
    }

    /// Whether to hold this layout's system sheet back: iOS refuses to present it while the last layout's is up, and
    /// nothing asks again (#704).
    var waits: Bool {
        #if os(iOS)
        ahead?.up ?? false
        #else
        false
        #endif
    }

    /// Whether the sheet closed here before this layout could show it. The system never presented it, so it reports
    /// nothing, and the layout before that did show it has gone (#741).
    var closedUnshown: Bool {
        #if os(iOS)
        owesDismissal && !rose && (wasOnPage || inherited)
        #else
        false
        #endif
    }

    /// Whether to report that the sheet closed: true once for each time it was open, in whichever layout it closed.
    func takeDismissal() -> Bool {
        defer { owesDismissal = false }
        return owesDismissal
    }

    /// The sheet has closed here.
    func closes() {
        // Closed as soon as it opened, which closes it for the layout before too.
        inherit()
        isOpen = false
        isPlaced = false
        closesNext()
    }

    /// The view that owns the sheet has come on screen.
    func arrives(in places: OuroKeptPlaces?, at now: ContinuousClock.Instant = .responsive) {
        gone = false
        self.places = places
        layout = places?.swaps ?? 0
        cameWithLayout = places?.swapped(within: OuroKeptPlaces.arrival, of: now) == true ? places?.lastSwap : nil
    }

    /// Whether this is `last` in another layout, and not the sheet of a row beside it. A row can stay on screen through a
    /// change of layout: one still there well after the change isn't on its way out, one loaded since is new, and
    /// one that came with a change long ago has outlived the layout it replaced (#791).
    private func follows(_ last: OuroBookSheetItem) -> Bool {
        guard !last.gone else { return true }
        guard last.layout != layout else { return false }
        func isFresh(_ one: OuroBookSheetItem) -> Bool { one.cameWithLayout.map { $0.duration(to: opened ?? .responsive) < .seconds(2) } ?? false }
        // Or `last` came moments ago and the layout has changed again since: this older one is back before it had gone.
        return isFresh(self) || isFresh(last) && (places?.swaps ?? 0) > last.layout
    }

    /// The sheet was closed here. While this layout fades out, the next one's is held back for it: that is the same sheet,
    /// so it closes too, or it would rise once this one has gone. Called by what closes the sheet as well as by
    /// ``closes()``: a view on its way out may not hear that its sheet closed. When a person closed it, the next one's
    /// closes with it even if it is up already, since that one tells the app, and has to know how.
    func closesNext() {
        guard let now = newest, now.inherited, now.waits || closeReason != nil else { return }
        now.close(closeReason)
    }

    /// The same sheet in the layout that has it open now, when that is another.
    private var newest: OuroBookSheetItem? {
        guard replaced, var now = next else { return nil }
        while let later = now.next { now = later }
        return now === self ? nil : now
    }

    /// If `last` hasn't closed, it is this sheet in the layout before, and the report is this one's to make, however long
    /// that layout takes to go. Another row's sheet reports for itself.
    private func inherit() {
        guard let last else { return }
        self.last = nil
        guard follows(last), last.isOpen, last.takeDismissal() else { return }
        last.isOpen = false
        inherited = true
        // Closed there in this same update: the report this one makes says how.
        if reason == nil { reason = last.takeReason() }
    }

    /// The fold reader draws the sheet on a book's page now, so its system sheet, if it had one, goes.
    func movesToPage() {
        wasOnPage = true
        #if os(iOS)
        rose = false
        #endif
    }

    /// The view that owns the sheet has gone. If the sheet closed in the same update, or was still closing, the view
    /// never sees its system sheet go: take away one that iOS would leave up, and report it here.
    func ownerWent(open: Bool) -> Bool {
        gone = true
        guard !open, owesDismissal else { leaveIfReplaced(); return false }
        #if os(iOS)
        if system?.isLeaving != true { replaced = true; leaveIfReplaced() }
        // Closed before anyone saw it.
        guard rose || wasOnPage || inherited else { owesDismissal = false; return false }
        #endif
        return takeDismissal()
    }

    /// This one's view has gone with its sheet open while one before is still on screen, as when a fade turns back half
    /// way, or goes on to a third layout and back to the first: that sheet has it again, with the report this one took.
    /// SwiftUI doesn't tell its view, which never left. Returns it, for the caller to hold (#741).
    func handsBack() -> OuroBookSheetItem? {
        guard gone, !replaced else { return nil }
        var back = before
        // Two layouts that took turns each have the other before them.
        var asked: Set<ObjectIdentifier> = []
        while let earlier = back, earlier.gone, asked.insert(earlier.id).inserted { back = earlier.before }
        guard let back, !back.gone, back.newest === self, back.isPresented() else { return nil }
        last = nil
        if inherited {
            back.owesDismissal = takeDismissal()
            back.isOpen = true
            inherited = false
        }
        return back
    }

    /// The sheet is open in this layout. `last` is the same sheet in the layout before, if that had it. While that one is up
    /// this one waits, and asks iOS for nothing: iOS refuses a second sheet, then may show it once the first has gone, by
    /// when it may have been closed here, and nothing takes it away (#741).
    func opens(after last: OuroBookSheetItem?, at now: ContinuousClock.Instant = .responsive) {
        opened = now
        forgetReason()
        self.last = last
        before = last
        // Once this update is over, when another row's sheet has closed. If this one has too, they are the same sheet.
        if let last {
            Task { @MainActor in
                if last.isPresented() || !isPresented() { inherit() } else { self.last = nil }
            }
        }
        isOpen = true
        isPlaced = true
        inherited = false
        replaced = false
        owesDismissal = true
        wasOnPage = false
        #if os(iOS)
        rose = false
        // This layout came back before its sheet, hidden for the next layout's, had finished rising.
        system?.show()
        guard let last else { return }
        // A layout that came and went while waiting never showed its own.
        let moving = last.waits ? last.ahead : last.up ? last : nil
        // The layout that came back is this one, with its sheet still up: nothing to wait for.
        ahead = moving === self ? nil : moving
        #endif
    }

    #if os(iOS)
    /// Called when this layout's system sheet is up after another layout has asked for its own: it rises only now, though
    /// iOS was asked for it before the layout was swapped, or its layout is slow to go. iOS has refused the new layout's
    /// sheet: hold that back, so that it is asked for again once this one has gone.
    fileprivate func holdNextBack() {
        if let now = newest, !now.up { now.ahead = self }
    }
    #endif

    /// Takes this layout's system sheet away when the layout has gone and another shows the sheet. iOS sometimes leaves
    /// it up: a Duo passes through a layout or two as it opens, and one that goes while its sheet is on its way up
    /// leaves that sheet on screen, over the next layout's.
    func leaveIfReplaced() {
        #if os(iOS)
        if gone, replaced { system?.leave() }
        #endif
    }
    /// The frame of what `.ouroSheet` is attached to, in global coordinates; empty until measured.
    var presenter: CGRect = .zero
    /// Goes up each time the view that owns the sheet is drawn again, so the fold reader draws the sheet again with
    /// what that view now holds.
    var tick = 0
}

/// The sheets an ``OuroFoldReader`` draws on a book's pages. `.ouroSheet` finds it in the environment.
@MainActor @Observable final class OuroBookSheetHost {
    private(set) var items: [OuroBookSheetItem] = []

    func holds(_ item: OuroBookSheetItem) -> Bool { items.contains { $0 === item } }
    func show(_ item: OuroBookSheetItem) { if !holds(item) { items.append(item) } }
    func hide(_ item: OuroBookSheetItem) { items.removeAll { $0 === item } }
}

extension EnvironmentValues {
    /// The nearest ``OuroFoldReader``'s host for sheets on a book's page; nil outside one.
    @Entry var ouroBookSheetHost: OuroBookSheetHost? = nil
}

/// A sheet opened in a book with no fold reader around it. Only the reader can draw a sheet on one page, so the
/// sheet falls back to a system sheet, centred across the fold. An app that works out the posture itself and sets
/// `\.ouroFoldPosture` gets this with nothing else to show for it, so the kit logs a fault.
enum OuroBookSheetFault {
    /// What to log when `modifier` opens a sheet in this posture, or nil when the sheet is where it should be.
    static func message(modifier: String, posture: OuroFoldPosture, insideReader: Bool) -> String? {
        guard posture.book != nil, !insideReader else { return nil }
        return "\(modifier) opened across the fold: the posture is a book, but no OuroFoldReader is above the view that opened the sheet, and only the reader can draw a sheet on one page. Fix: lay the screen out inside OuroFoldReader instead of setting \\.ouroFoldPosture yourself."
    }

    static func report(modifier: String, posture: OuroFoldPosture, insideReader: Bool) {
        guard let message = message(modifier: modifier, posture: posture, insideReader: insideReader) else { return }
        Logger(subsystem: "bot.ouro.hx", category: "OuroFoldSheet").fault("\(message, privacy: .public)")
    }
}

/// Every open sheet of a book, each on its page, over the fold reader's content.
struct OuroBookSheetLayer: View {
    let split: OuroFoldSplit
    let host: OuroBookSheetHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, in this view's own body, so the layer is drawn again when a sheet opens or closes.
        let items = host.items
        ZStack(alignment: .topLeading) {
            if !items.isEmpty {
                GeometryReader { proxy in
                    let origin = proxy.frame(in: .global).origin
                    ZStack(alignment: .topLeading) {
                        ForEach(items) { item in
                            let presenter = item.presenter.isEmpty ? nil : item.presenter.offsetBy(dx: -origin.x, dy: -origin.y)
                            OuroBookSheetPage(item: item, page: OuroSheetMetrics.bookPage(split, presenter: presenter))
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(OuroMotion.animation(.base, reduceMotion: reduceMotion), value: items.count)
    }
}

/// One sheet on its page: the page dimmed behind it (a tap there closes the sheet), the sheet floating at the
/// page's bottom. The other page is left as it is, and stays in reach of sight, not of VoiceOver: the sheet is modal.
private struct OuroBookSheetPage: View {
    let item: OuroBookSheetItem
    let page: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false

    var body: some View {
        // Read so the sheet is drawn again when the view that owns it is.
        let _ = item.tick
        ZStack(alignment: .bottom) {
            Color.black.opacity(OuroSheetMetrics.bookScrimOpacity)
                .contentShape(Rectangle())
                .onTapGesture { item.close(.outsidePress) }
                .accessibilityHidden(true)
            item.make(page.height)
                .frame(maxWidth: OuroSheetMetrics.bookMaxWidth)
                .padding(OuroSheetMetrics.floatingInset)
                // It rises into place, as a sheet does; under Reduce Motion it only fades in with its page's dimming.
                .offset(y: risen || reduceMotion ? 0 : 48)
        }
        .frame(width: page.width, height: page.height)
        .clipped()
        .offset(x: page.minX, y: page.minY)
        // A container first: without it SwiftUI gives the trait and the action to the sheet inside, which becomes one
        // element with nothing in it for VoiceOver to reach.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        // VoiceOver's two-finger scrub closes it, as it does a system sheet.
        .accessibilityAction(.escape) { item.close(.escape) }
        .onAppear { withAnimation(OuroMotion.animation(.base, reduceMotion: reduceMotion)) { risen = true } }
    }
}

#if os(iOS)
import UIKit

/// Behind a system sheet's content: finds the sheet, for ``OuroBookSheetItem/leaveIfReplaced()``.
struct OuroSystemSheet: UIViewControllerRepresentable {
    let item: OuroBookSheetItem

    func makeUIViewController(context: Context) -> Controller { Controller(item) }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private let item: OuroBookSheetItem
        private var heights: NSKeyValueObservation?

        init(_ item: OuroBookSheetItem) {
            self.item = item
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            item.system = self
            item.leaving = false
            item.pulled = false
            item.up = true
            item.rose = true
            item.ahead = nil
            item.holdNextBack()
            item.leaveIfReplaced()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let sheet = self.sheet
            guard sheet.isBeingDismissed else { return }
            item.leaving = true
            item.pulled = sheet.transitionCoordinator?.initiallyInteractive == true
                || Self.isPulled(sheet.presentationController?.containerView)
        }

        /// Whether a finger is, or on this turn of the run loop was, dragging anything in `view`.
        private static func isPulled(_ view: UIView?) -> Bool { isPanned(view, in: [.began, .changed, .ended]) }

        /// Whether a finger is dragging anything in the sheet and hasn't let go, or let go too early to close it.
        fileprivate var isHeldOrSpringingBack: Bool {
            sheet.transitionCoordinator?.isCancelled == true
                || Self.isPanned(sheet.presentationController?.containerView, in: [.began, .changed])
        }

        private static func isPanned(_ view: UIView?, in states: Set<UIGestureRecognizer.State>) -> Bool {
            guard let view else { return false }
            return view.gestureRecognizers?.contains { $0 is UIPanGestureRecognizer && states.contains($0.state) } == true
                || view.subviews.contains { isPanned($0, in: states) }
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            item.seated += 1
            // On the next turn of the run loop: whoever is setting them is still at work.
            heights = sheet.sheetPresentationController?.observe(\.detents) { [item] _, _ in
                Task { @MainActor in item.seated += 1 }
            }
        }

        private var sheet: UIViewController {
            var sheet: UIViewController = self
            while let parent = sheet.parent { sheet = parent }
            return sheet
        }

        /// Whether the sheet can be pulled to another height. Counted, never measured: iOS's own detents crash when asked
        /// for their height with a resolution context that isn't iOS's.
        fileprivate var resizes: Bool { (sheet.sheetPresentationController?.detents.count ?? 0) > 1 }

        /// UIKit counts a sheet as still opening here, and won't dismiss it until the next turn of the run loop.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            Task { @MainActor [item] in item.leaveIfReplaced() }
        }

        /// On the next turn of the run loop: UIKit hasn't finished with the dismissal here.
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            Task { @MainActor [item] in item.up = false }
        }

        fileprivate var isLeaving: Bool { sheet.isBeingDismissed }

        fileprivate func show() { sheet.presentationController?.containerView?.isHidden = false }

        /// Hidden at once, so there are never two to see; dismissed as soon as UIKit allows it.
        fileprivate func leave() {
            let sheet = self.sheet
            sheet.presentationController?.containerView?.isHidden = true
            if !sheet.isBeingPresented, !sheet.isBeingDismissed { sheet.presentingViewController?.dismiss(animated: false) }
        }
    }
}
#endif

extension View {
    /// Keeps `item.around` as it is here. `@Environment(\.self)` can't: SwiftUI brings that copy up to date only when a
    /// value the view has read from it changes, so a sheet's first opening got the colour scheme, text size and theme
    /// from before.
    func ouroKeepsSurroundings(for item: OuroBookSheetItem) -> some View {
        #if os(iOS)
        _ = OuroKeyboardWatch.shared
        #endif
        return transformEnvironment(\.self) { now in
            let now = now
            item.around.withLockUnchecked { $0 = now }
            Task { @MainActor in if item.onPage { item.tick &+= 1 } }
        }
    }

    /// Around a system sheet's content.
    @ViewBuilder func ouroSystemSheet(_ item: OuroBookSheetItem) -> some View {
        #if os(iOS)
        background(OuroSystemSheet(item: item).accessibilityHidden(true)).modifier(OuroEvenSides(item: item)).modifier(OuroKeyboardSpace())
        #else
        self
        #endif
    }

    /// Gives an app's own sheet content room on a Mac. `.ouroSheet` fits itself to its content there.
    @ViewBuilder func ouroMacSheetRoom() -> some View {
        #if os(macOS)
        OuroMacSheetRoom { VStack { self } }
        #else
        self
        #endif
    }
}

#if os(macOS)
/// A Mac has no detents and sizes a sheet to its content's ideal size, which a list or a scroll view doesn't give, so one
/// opened as little more than its title. Content that takes whatever room it is offered gets at least
/// `OuroSheetMetrics.macRoom`, or the most it can fill if that is less; content with a fixed size keeps it.
private struct OuroMacSheetRoom: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        var size = content.sizeThatFits(proposal)
        let own = content.sizeThatFits(.unspecified), most = content.sizeThatFits(.infinity), room = OuroSheetMetrics.macRoom
        let growsTaller = most.height > own.height + 1
        // A scroll view is only as wide as its words however much it's offered, so its width counts as open unless it's fixed.
        let isFixedWidth = abs(most.width - own.width) <= 1 && abs(content.sizeThatFits(.zero).width - own.width) <= 1
        if most.width > own.width + 1 {
            size.width = max(size.width, min(room.width, most.width))
        } else if growsTaller && !isFixedWidth {
            size.width = max(size.width, room.width)
        }
        if growsTaller { size.height = max(size.height, min(room.height, most.height)) }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size))
    }
}
#endif

#if os(iOS)
/// Gives a sheet that opens below a shut iPhone Duo's clock the same margin on both sides (#498), and keeps its words
/// wrapped as they are when it is pulled up beside the clock (#648).
private struct OuroEvenSides: ViewModifier {
    let item: OuroBookSheetItem
    /// The answer alone, never the measurements: those can change on every frame while a sheet opens or closes, and each
    /// change to state here runs this modifier again.
    @State private var margins: OuroSheetMetrics.SideMargins?
    /// What the sheet was last judged from. The body never reads it.
    @State private var sides: OuroSheetMetrics.Sides?
    /// The sheet's height when the clock last touched it. The body never reads it, so it redraws nothing.
    @State private var besideClock: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func judge() {
        guard let sides else { return }
        let even = sides.evens(besideClock: &besideClock, window: item.system?.view.window?.bounds.height)
        let now = sides.margins(even: even, resizes: item.system?.resizes == true)
        guard now != margins else { return }
        withAnimation(OuroSheetMetrics.SideMargins.animation(from: margins, to: now, reduceMotion: reduceMotion)) { margins = now }
    }

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(EdgeInsets(top: 0, leading: margins?.leading ?? 0, bottom: 0, trailing: margins?.trailing ?? 0))
            .ignoresSafeArea(.container, edges: margins == nil ? [] : .horizontal)
            // Asked across the whole sheet: iOS 27.2 tells a view about the clock only when the view reaches under it,
            // and the content stops short of it (anyhoo#1444).
            .background {
                GeometryReader { sheet in
                    let insets = sheet.safeAreaInsets
                    let iPad = UIDevice.current.userInterfaceIdiom == .pad
                    Color.clear
                        .onGeometryChange(for: OuroSheetMetrics.Sides.self) {
                            OuroSheetMetrics.Sides(insets, height: $0.size.height, bottom: $0.frame(in: .global).maxY,
                                                    occlusions: $0.ouroOcclusions(iPad: iPad))
                        } action: { sides = $0; judge() }
                        .ignoresSafeArea()
                }
            }
            .onChange(of: item.seated) { judge() }
    }
}
#endif
