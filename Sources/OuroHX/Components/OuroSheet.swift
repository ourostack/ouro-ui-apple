public import SwiftUI

/// The resolved colours of a sheet as seen: the page's background in light, the raised popover colour in dark (so a
/// sheet has an edge over a dimmed black page), with its words at 5:1 (7:1 under increased contrast).
public struct OuroSheetPalette: Sendable {
    public var title: Color.Resolved
    public var description: Color.Resolved
    public var surface: Color.Resolved
    /// The close button's disc: the theme's muted fill, a step off the surface.
    public var closeFill: Color.Resolved
    /// The close button's xmark, readable on its disc.
    public var closeMark: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        surface = OuroInk.r(style.scheme == .dark ? c.popover : c.background)
        // Always a visible step off the surface, even where a theme's muted colour is the popover's.
        closeFill = OuroColor.push(OuroInk.r(c.muted), against: surface, to: 1.2)
        closeMark = OuroInk.readable(OuroInk.r(c.mutedForeground), on: closeFill, style)
        title = OuroInk.readable(OuroInk.r(c.foreground), on: surface, style)
        description = OuroInk.readable(OuroInk.r(c.mutedForeground), on: surface, style)
    }
}

/// Metrics and motion every Ouro sheet shares, as data.
public enum OuroSheetMetrics {
    /// How much of its words' colour a sheet's rim takes: a hairline in dark, so it doesn't melt into the dimmed
    /// page; none in light, where the page dims to grey around a white sheet.
    public static func rimOpacity(scheme: ColorScheme) -> Double { scheme == .dark ? 0.12 : 0 }
    /// The rim's width, in points.
    public static let rimWidth: CGFloat = 0.5
    /// How large iOS 26 and later draw a sheet below its full height: 96%, measured in the gallery's UI tests (a
    /// 44-point button reads 42.2 points on screen).
    public static let drawnScale: CGFloat = 0.96
    /// The touch target inside a sheet, in layout points: 46, so that drawn at ``drawnScale`` it is still 44.
    /// `.ouroSheet` sets it as `ouroTouchTarget` for its content, so ``OuroButton``s there grow to match.
    public static let touchTarget: CGFloat = 46
    /// The close button's target, in layout points (44 as drawn).
    public static let closeTarget: CGFloat = touchTarget
    /// The close button's drawn disc, inside its target: 44 points, the size of iOS 26's own sheet close button.
    public static let closeDisc: CGFloat = 44
    /// The close button's glyph: 17 points, semibold, fixed so it stays inside its disc at every text size.
    public static let closeGlyph: CGFloat = 17

    /// Whether a sheet shows its grabber: only with several heights to drag between. A sheet that fits its content,
    /// or has one detent, has none, as on Apple's own.
    public static func showsGrabber(detents: Set<PresentationDetent>?) -> Bool { (detents?.count ?? 0) > 1 }

    /// How far iOS 26 floats a sheet in from the screen's edges when it is shorter than the screen, in points: a
    /// `.height` detent's sheet ends this far above the bottom (measured on an iPhone Duo held as a tabletop, Xcode 27.1:
    /// x 8, and 8 short of the bottom).
    public static let floatingInset: CGFloat = 8

    /// The detents a sheet rests at, in `posture`. Without `detents` it fits its content (`fitted`). Held as a
    /// tabletop, it rests on the lower half, the part flat on the table: no taller than that half less the
    /// ``floatingInset`` it floats above the bottom, so its top never crosses the fold and what is above stays in view,
    /// and its content scrolls when there is more. Spoonjoy's cook mode puts its controls below the fold for the same
    /// reason. Every other posture keeps the sheet's own detents.
    public static func detents(_ detents: Set<PresentationDetent>?, fitted: CGFloat, posture: OuroFoldPosture) -> Set<PresentationDetent> {
        if let split = posture.tabletop {
            let room = max(0, split.second.height - floatingInset)
            return [.height(detents == nil ? min(fitted, room) : room)]
        }
        return detents ?? [.height(fitted)]
    }

    /// The page of a book a sheet rests on, so it never sits across the fold: the page that holds the middle of
    /// `presenter` (the frame of what `.ouroSheet` is attached to, in the fold reader's coordinates). Something that
    /// spans both pages, or an unknown frame, gives the leading page.
    public static func bookPage(_ split: OuroFoldSplit, presenter: CGRect?) -> CGRect {
        guard let presenter, !presenter.isEmpty else { return split.first }
        let spansBoth = presenter.minX < split.fold.minX && presenter.maxX > split.fold.maxX
        return !spansBoth && presenter.midX >= split.fold.midX ? split.second : split.first
    }

    /// How tall a sheet is on a book's page `page` points tall: it floats ``floatingInset`` in from the page's top
    /// and bottom. Without `detents` it fits its content (`fitted`) up to that room, and scrolls when there is more;
    /// with detents it takes the room.
    public static func bookHeight(_ detents: Set<PresentationDetent>?, fitted: CGFloat, page: CGFloat) -> CGFloat {
        let room = max(0, page - 2 * floatingInset)
        return detents == nil ? min(fitted, room) : room
    }

    /// Whether a sheet `height` points tall gives its content the same margin on both sides. On a shut iPhone Duo iOS keeps a strip
    /// down one side for the clock, all the way down, so a sheet that opens below the clock sits off centre. It does when
    /// the sides differ and nothing in `occlusions` (in the sheet's points) reaches the sheet; not when nobody can say
    /// where the clock is.
    public static func evensSides(_ insets: EdgeInsets, height: CGFloat, occlusions: [CGRect]?) -> Bool {
        guard let occlusions, insets.leading != insets.trailing else { return false }
        return !occlusions.contains { $0.minY < height && $0.maxY > 0 }
    }

    /// What a sheet's sides are judged from: its height, where its bottom is in the window, whether the clock reaches it, and ``evensSides(_:height:occlusions:)``.
    struct Sides: Equatable, Sendable {
        var height: CGFloat, bottom: CGFloat, clock: Bool, even: Bool
        var leading: CGFloat, trailing: CGFloat

        init(_ insets: EdgeInsets, height: CGFloat, bottom: CGFloat, occlusions: [CGRect]?) {
            self.height = height.rounded()
            self.bottom = bottom.rounded()
            leading = insets.leading
            trailing = insets.trailing
            even = OuroSheetMetrics.evensSides(insets, height: height, occlusions: occlusions)
            clock = !even && occlusions != nil && insets.leading != insets.trailing
        }

        /// Whether the sheet's two sides are the same now. iOS tells it about the clock only while the two touch, so a sheet
        /// sliding away seems clear of it (#556). `besideClock` is the height the sheet had when they last touched. Sliding
        /// keeps that height and takes the sheet past the bottom of its window. A sheet the keyboard had lifted keeps its
        /// height too, but comes back to rest inside the window, clear of the clock, and is even from then on. `window` is the
        /// window's height; nil when the sheet has none.
        func evens(besideClock: inout CGFloat?, window: CGFloat?) -> Bool {
            let leaving = window.map { bottom > $0 + 1 } ?? true
            if clock { besideClock = height } else if !leaving { besideClock = nil }
            return even && besideClock != height
        }

        /// The margins the sheet keeps itself, or nil to leave them to iOS. A sheet that can be pulled to another height
        /// (`resizes`) is as wide below the clock as beside it, so its words wrap the same at every height and only slide
        /// across as the two meet (#648). That holds even when none of its heights reaches the clock: iOS's own heights
        /// crash when asked how tall they are. Any other sheet below the clock lays out to both edges.
        func margins(even isEven: Bool, resizes: Bool) -> SideMargins? {
            guard even || clock else { return nil }
            guard resizes else { return isEven ? SideMargins(leading: 0, trailing: 0) : nil }
            let half = (leading + trailing) / 2
            return isEven ? SideMargins(leading: half, trailing: half) : SideMargins(leading: leading, trailing: trailing)
        }
    }

    /// What a sheet keeps clear at its sides, in points.
    struct SideMargins: Equatable, Sendable {
        var leading: CGFloat, trailing: CGFloat
        var total: CGFloat { leading + trailing }

        /// Only a slide is animated: as wide before as after, so nothing wraps again on the way. None under Reduce Motion,
        /// where the kit's animation is a fade, which would still draw the move.
        static func animation(from old: SideMargins?, to new: SideMargins?, reduceMotion: Bool) -> Animation? {
            guard let old, old.total == new?.total, !reduceMotion else { return nil }
            return OuroMotion.animation(.layout, reduceMotion: false)
        }
    }

    /// The widest a sheet is on a book's page, in points; a wider page keeps it centred.
    public static let bookMaxWidth: CGFloat = 560
    /// The corner radius of a sheet on a book's page, in points (a continuous corner).
    public static let bookCornerRadius: CGFloat = 28
    /// The least room `.ouroFoldSheet` gives a list, a scroll view or other content that grows, on a Mac.
    static let macRoom = CGSize(width: 460, height: 520)
    /// How dark the page behind a sheet on a book's page is dimmed; the other page is left as it is.
    public static let bookScrimOpacity: Double = 0.32

    /// A bottom inset larger than this, in points, is the keyboard rather than the home indicator's safe area.
    static let keyboardInset: CGFloat = 100
    /// The room kept above a focused field as a whole-sheet scroll brings it into view, in points.
    public static let keyboardFieldMargin: CGFloat = 16

    /// Where a whole-sheet scroll goes as the keyboard comes up at the accessibility sizes, as a content offset: as
    /// far toward its end (the actions) as keeps the focused `field` (in content coordinates) in view, its top first
    /// when it can't all fit; the end with no field. `viewport` is the scroll view's height, the insets what the
    /// safe area and keyboard cover of it.
    ///
    /// Neither edge of the room shown cuts through words or the actions: the keyboard's edge never falls inside the
    /// `actions` row, and the top edge never inside the `header`'s words except at one of `stops` (the gaps between
    /// their lines). Where the first answer would, the nearest offset that cuts nothing and keeps the field in view
    /// wins, even past the end (the caller pads the content to reach it); where none does, the first answer stands.
    public static func keyboardOffset(field: CGRect?, actions: ClosedRange<CGFloat>? = nil,
                                      header: ClosedRange<CGFloat>? = nil, stops: [CGFloat] = [],
                                      contentHeight: CGFloat, viewport: CGFloat, topInset: CGFloat,
                                      bottomInset: CGFloat) -> CGFloat {
        let start = -topInset
        let end = max(start, contentHeight + bottomInset - viewport)
        guard let field else { return end }
        let room = viewport - topInset - bottomInset
        var y = max(start, min(end, field.minY - keyboardFieldMargin - topInset))
        // The room shown ends at the keyboard's edge; the field is above the actions, so stopping short keeps it in view.
        func cutsActions(_ y: CGFloat) -> Bool {
            guard let actions else { return false }
            let shownEnd = y + topInset + room
            return actions.lowerBound < shownEnd - 0.5 && actions.upperBound > shownEnd + 0.5
        }
        if cutsActions(y) { y = max(start, actions!.lowerBound - topInset - room) }
        func cutsHeader(_ y: CGFloat) -> Bool {
            guard let header else { return false }
            let top = y + topInset
            return header.lowerBound < top - 0.5 && header.upperBound > top + 0.5 && !stops.contains { abs($0 - top) <= 0.5 }
        }
        func fieldInView(_ y: CGFloat) -> Bool {
            let top = y + topInset
            return field.minY >= top - 0.5 && (field.maxY <= top + room + 0.5 || field.minY <= top + keyboardFieldMargin + 0.5)
        }
        guard cutsHeader(y) else { return y }
        var candidates = stops.map { $0 - topInset } + [start, field.minY - keyboardFieldMargin - topInset]
        if let header { candidates.append(header.upperBound - topInset) }
        if let actions { candidates += [actions.lowerBound - topInset - room, actions.upperBound - topInset - room] }
        let fits = candidates.filter { $0 >= start - 0.5 && !cutsHeader($0) && !cutsActions($0) && fieldInView($0) }
        return fits.min { abs($0 - y) < abs($1 - y) } ?? y
    }


    /// The accessibility identifier of every `.ouroSheet`'s content, which `OuroHXTesting`'s audit looks for.
    public static let accessibilityIdentifier = "ouro.sheet"

    /// The accessibility identifier of every `.ouroSheet`'s close button.
    public static let closeIdentifier = "ouro.sheet.close"

    /// Whether a sheet is drawn at ``drawnScale``, judged by its close button: drawn shorter than its layout size
    /// (``closeTarget``), as it is in a sheet below full height on iOS 26 and later, and never on macOS or before
    /// iOS 26. Xcode's audit reads the scaled text as "Text clipped"; `ouroAccessibilityAudit` excuses that inside
    /// such a sheet only.
    public static func isDrawnScaled(closeButtonHeight: CGFloat) -> Bool {
        closeButtonHeight > 0 && closeButtonHeight < closeTarget * (1 + drawnScale) / 2
    }

    /// A sheet slides up from the bottom, as the system's do. Under Reduce Motion it appears without sliding and its
    /// content crossfades in.
    public static func presentation(reduceMotion: Bool) -> OuroAppearance {
        .choose(.move(edge: .bottom), reduceMotion: reduceMotion)
    }

    /// The transaction a sheet opens and closes in, its close button included: without animation under Reduce Motion.
    public static func transaction(reduceMotion: Bool) -> Transaction {
        var t = Transaction()
        t.disablesAnimations = presentation(reduceMotion: reduceMotion) == .fade
        return t
    }
}

extension View {
    /// Presents a sheet with Ouro HX's header, body and actions row: web's `Sheet`.
    ///
    /// ```swift
    /// .ouroSheet(isPresented: $saving, title: "Save to cookbook") {
    ///     CookbookList()
    /// } footer: {
    ///     OuroButton("Save", fullWidth: true) { save(); saving = false }
    /// }
    /// ```
    ///
    /// - The title names the sheet for VoiceOver and is its heading; `hideTitle` hides it visually only.
    /// - Its close button, at the top, is 44 points as drawn and named `closeLabel`, so VoiceOver users can always close it.
    ///   VoiceOver reads it last, after the content and the actions, and Escape presses it (core's `focus.order` and
    ///   `keyboard.operable`), unless a dialog presented inside the sheet is open. However the sheet closes, VoiceOver
    ///   then goes back to the control that opened it (`focus.returns`).
    /// - Without `detents` the sheet fits its content (up to the screen); pass `[.medium, .large]` to let it rest
    ///   at half height and drag up.
    /// - iOS draws a sheet below full height at 96%, so controls inside are sized to 46 points (`ouroTouchTarget`);
    ///   size your own rows with `@Environment(\\.ouroTouchTarget)` to match.
    /// - The body scrolls when it is taller than the sheet; `footer` is the actions row, full width, primary last. At
    ///   the accessibility sizes the whole sheet scrolls, title and actions too, and while the keyboard is up the
    ///   field being typed in stays in view, and the actions under it when they fit, never cut by the keyboard's edge:
    ///   a field last, just above the actions, brings them into view; one higher up keeps its own place in sight. Once someone scrolls, the
    ///   sheet stays where they put it.
    /// - Under Reduce Motion it appears without sliding up, and its content crossfades in.
    /// - Inside an ``OuroFoldReader``, on an iPhone Duo: held as a tabletop it rests below the fold, and open as a
    ///   book it rests on the page that opened it, never across the fold (see the Folding article).
    public func ouroSheet<Content: View, Footer: View>(
        isPresented: Binding<Bool>,
        title: String,
        description: String? = nil,
        hideTitle: Bool = false,
        detents: Set<PresentationDetent>? = nil,
        closeLabel: String = "Close",
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) -> some View {
        OuroAccessibleName.check(title, as: "ouroSheet's title")
        OuroAccessibleName.check(closeLabel, as: "ouroSheet's closeLabel")
        return modifier(OuroSheetModifier(isPresented: isPresented, title: title, description: description, hideTitle: hideTitle, detents: detents, closeLabel: closeLabel, onDismiss: onDismiss, sheetContent: content, footer: footer))
    }

    /// A sheet with no actions row.
    public func ouroSheet<Content: View>(
        isPresented: Binding<Bool>,
        title: String,
        description: String? = nil,
        hideTitle: Bool = false,
        detents: Set<PresentationDetent>? = nil,
        closeLabel: String = "Close",
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        ouroSheet(isPresented: isPresented, title: title, description: description, hideTitle: hideTitle, detents: detents, closeLabel: closeLabel, onDismiss: onDismiss, content: content) { EmptyView() }
    }
}

private struct OuroSheetModifier<SheetContent: View, Footer: View>: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let description: String?
    let hideTitle: Bool
    let detents: Set<PresentationDetent>?
    let closeLabel: String
    let onDismiss: (() -> Void)?
    let sheetContent: () -> SheetContent
    let footer: () -> Footer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ouroFoldPosture) private var posture
    @Environment(\.ouroBookSheetHost) private var bookSheets
    @Environment(\.ouroKeptStates) private var kept
    @Environment(\.ouroKeptScope) private var outerScope
    /// The presentation, mirrored from `isPresented` so that under Reduce Motion it can change without animation.
    @State private var shown = false
    @State private var focusReturn = OuroFocusReturn()
    @State private var bookSheet = OuroBookSheetItem()

    private var scope: String { OuroKeptStates.scope(in: outerScope, of: SheetContent.self) }

    /// In a book, inside a fold reader, the sheet rests on the page that opened it and the reader draws it; a system
    /// sheet would sit across the fold.
    private var onBookPage: Bool { bookSheets != nil && posture.book != nil }

    private func close() { bookSheet.close() }

    /// Hands the fold reader the sheet as it is now. Called as this view is drawn, so the sheet shows what the view
    /// holds; the reader draws it again on the next turn of the run loop.
    private func refreshBookSheet() {
        guard shown, onBookPage else { return }
        let item = bookSheet
        let scope = self.scope
        item.make = { page in
            AnyView(OuroSheetBody(title: title, description: description, hideTitle: hideTitle, detents: detents, closeLabel: closeLabel, close: close, content: sheetContent, footer: footer, bookPage: page)
                .environment(\.ouroKeptScope, scope)
                .environment(\.self, item.around.withLockUnchecked { $0 }))
        }
        Task { @MainActor in item.tick &+= 1 }
    }

    /// Shows the sheet on its page of the book, or takes it away; when it closes there, focus goes back to what
    /// opened it, as after a system sheet.
    private func placeBookSheet() {
        if shown { OuroBookSheetFault.report(modifier: ".ouroSheet", posture: posture, insideReader: bookSheets != nil) }
        let was = bookSheets?.holds(bookSheet) ?? false
        if shown, onBookPage { bookSheets?.show(bookSheet); bookSheet.movesToPage() } else { bookSheets?.hide(bookSheet) }
        if !shown, was || bookSheet.closedUnshown { focusReturn.restore(); reportDismissal() }
    }

    private func reportDismissal() { if bookSheet.takeDismissal() { onDismiss?() } }

    func body(content: Content) -> some View {
        let onBookPage = self.onBookPage
        let bookSheet = self.bookSheet
        let _ = bookSheet.close = { [weak bookSheet, shown = $shown, reduceMotion] in
            withTransaction(OuroSheetMetrics.transaction(reduceMotion: reduceMotion)) { shown.wrappedValue = false }
            bookSheet?.closesNext()
        }
        let _ = refreshBookSheet()
        let _ = bookSheet.onPage = onBookPage
        let _ = bookSheet.isPresented = { [presented = $isPresented] in presented.wrappedValue }
        // Read here, so the view is drawn again once the last layout's sheet has gone.
        let waits = bookSheet.waits || bookSheet.waitsUnplaced(behind: kept?.held(scope))
        content
            .ouroKeepsSurroundings(for: bookSheet)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bookSheet.presenter = $0 }
            .onAppear {
                bookSheet.arrives(in: kept?.places)
                shown = isPresented
                if shown { bookSheet.opens(after: kept?.hold(scope, bookSheet)) }
                placeBookSheet()
            }
            .onDisappear {
                bookSheets?.hide(bookSheet)
                if bookSheet.ownerWent(open: isPresented) { onDismiss?() }
                if isPresented, let back = bookSheet.handsBack() { _ = kept?.hold(scope, back) }
            }
            .onChange(of: onBookPage) { placeBookSheet() }
            .onChange(of: isPresented) { _, now in
                if now { focusReturn.remember() }
                // Not as `shown` changes: a layout swapped for another shows a sheet that was open already.
                kept?.forget(scope: scope)
                if now { bookSheet.opens(after: kept?.hold(scope, bookSheet)) } else { bookSheet.closes() }
                guard now != shown else { return }
                withTransaction(OuroSheetMetrics.transaction(reduceMotion: reduceMotion)) { shown = now }
            }
            .onChange(of: shown) { _, now in
                if isPresented != now { isPresented = now }
                placeBookSheet()
            }
            // However it closed, focus goes back to what opened it once it has gone. (Leaving for a book's page, as
            // the Duo is opened flat with the sheet up, is not closing.)
            .sheet(isPresented: Binding(get: { shown && !onBookPage && !waits }, set: { if !$0, !bookSheet.onPage, !bookSheet.gone { shown = false; bookSheet.closesNext() } }),
                   onDismiss: { if !shown { focusReturn.restore(); reportDismissal() } }) {
                OuroSheetBody(title: title, description: description, hideTitle: hideTitle, detents: detents, closeLabel: closeLabel, close: close, content: sheetContent, footer: footer)
                    .environment(\.ouroTouchTarget, OuroSheetMetrics.touchTarget)
                    .environment(\.ouroFoldPosture, posture)
                    .environment(\.ouroKeptScope, scope)
                    .ouroSystemSheet(bookSheet)
            }
    }
}

struct OuroSheetBody<Content: View, Footer: View>: View {
    let title: String
    let description: String?
    let hideTitle: Bool
    let detents: Set<PresentationDetent>?
    let closeLabel: String
    let close: () -> Void
    let content: () -> Content
    let footer: () -> Footer
    /// The height of the book's page the sheet rests on, when a fold reader draws it there and not the system.
    var bookPage: CGFloat? = nil
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.ouroFoldPosture) private var posture
    @State private var header: CGFloat = 60
    @State private var bodyHeight: CGFloat = 200
    @State private var footerHeight: CGFloat = 0
    /// The room the sheet leaves for its toasts, 0 when none shows: under the header, or above it when the whole sheet
    /// scrolls, so everything in the sheet can be read and pressed while they show.
    @State private var toastRoom: CGFloat = 0
    /// Brings the field being typed in back into view after a toast arriving or leaving has moved it.
    @State private var showsField: Task<Void, Never>?
    /// How much of the toasts has moved off the top, while they scroll away with the sheet.
    @State private var toastsHidden: CGFloat = 0
    /// Whether someone is scrolling the sheet or its body now, and whether they have since the field took focus.
    @State private var scrolling = false
    @State private var scrolledByHand = false
    /// The whole-sheet scroll's height and the insets on it, as the scroll view reports them.
    @State private var room = SheetRoom()
    /// How much of the sheet the keyboard really covers, measured with UIKit's keyboard layout guide.
    @State private var keyboardCover: CGFloat?
    /// The bottom inset with the keyboard down: the home indicator's safe area.
    @State private var restingBottom: CGFloat = 0
    /// The room the sheet shows: its height less what the keyboard and safe areas inset. With the keyboard up, iOS 27
    /// lifts a fitted sheet clear of it yet still insets the scroll by the keyboard's whole height (333 points over a
    /// 379-point sheet, which squeezed the body to nothing), so the keyboard's inset is capped at what it covers.
    private var shown: CGFloat {
        let bottom = room.bottom > OuroSheetMetrics.keyboardInset
            ? min(room.bottom, keyboardCover.map { max($0, restingBottom) } ?? room.bottom) : room.bottom
        return max(0, room.container - room.top - bottom)
    }
    /// Whether, with the keyboard up at the accessibility sizes, the whole-sheet scroll keeps the focused field (and
    /// the actions, when they fit) in view as sizes change: from the keyboard's arrival until someone scrolls.
    @State private var followsKeyboard = false
    /// Room after the actions, with the keyboard up, so the sheet can stop where neither edge cuts words.
    @State private var keyboardTail: CGFloat = 0
    #if os(iOS) || os(visionOS)
    @State private var scrollHost = OuroSheetScrollHost()
    #endif

    /// Header, body and actions row, measured as laid out, and the home indicator's room under them: the sheet's height
    /// holds its safe area too, so without it the body was squeezed by the difference and a field in it was cut (#621).
    private var fittedHeight: CGFloat { max(160, header + toastRoom + bodyHeight + footerHeight + max(16, restingBottom)) }
    private var restingDetents: Set<PresentationDetent> { OuroSheetMetrics.detents(detents, fitted: fittedHeight, posture: posture) }
    /// At the accessibility sizes the whole sheet scrolls, title and actions too, not only its body.
    private var wholeSheetScrolls: Bool { typeSize.isAccessibilitySize }
    /// What the title, the toasts, the actions and a little of the body need below the accessibility sizes.
    private var roomNeeded: CGFloat { header + toastRoom + min(bodyHeight, OuroSheetMetrics.touchTarget + 16) + footerHeight }
    /// Whether the toasts can scroll away with the sheet, which then scrolls as a whole at any text size: they would leave
    /// too little of it, as in a sheet 200 points tall or on a phone on its side with the keyboard up.
    private var toastsScroll: Bool {
        toastRoom > 0 && shown > 0 && (wholeSheetScrolls ? toastRoom > shown / 2 : roomNeeded > shown + 0.5)
    }
    private var toastsBelow: CGFloat {
        #if os(macOS)
        header
        #else
        // They keep to the top of what shows, so one that arrives is seen wherever the sheet is scrolled to.
        toastsScroll ? max(0, toastsLead - (room.offset ?? 0)) - min(toastsHidden, pastToasts(room.offset)) : toastsLead
        #endif
    }
    /// What sits above the toasts' room in the sheet.
    private var toastsLead: CGFloat { wholeSheetScrolls ? 0 : header }
    /// How far the sheet is scrolled past where its toasts reach the top.
    private func pastToasts(_ offset: CGFloat?) -> CGFloat { max(0, (offset ?? 0) - toastsLead) }
    private var toastSpace: some View { Color.clear.frame(height: toastRoom).accessibilityHidden(true) }

    private func leaveRoom(_ height: CGFloat) {
        guard height != toastRoom else { return }
        let keeps = keepsField
        withAnimation(visible ? OuroToastMetrics.arrival(reduceMotion: reduceMotion).animation : nil) { toastRoom = height }
        if height == 0 { toastsHidden = 0 }
        if keeps { showField() }
    }

    /// A toast arrived: it shows even where the others had scrolled away.
    private func toastArrived() {
        let keeps = keepsField
        toastsHidden = 0
        if keeps { showField() }
    }

    /// Whether the field being typed in is in view, or on its way back, so a toast mustn't move it out. One that someone
    /// scrolled away from stays away.
    private var keepsField: Bool {
        if showsField != nil { return true }
        #if os(macOS)
        return !scrolling && surface.showsFocusedField()
        #else
        return !scrolling && scrollHost.showsFocusedField()
        #endif
    }

    private func followScroll(_ phase: ScrollPhase) {
        scrolling = phase == .interacting || phase == .decelerating
        guard phase == .interacting else { return }
        scrolledByHand = true
        showsField?.cancel()
        showsField = nil
        #if os(iOS) || os(visionOS)
        followsKeyboard = false
        scrollHost.follows = false
        #endif
    }

    private func showField() {
        showsField?.cancel()
        // Once it is laid out, again once a fitted sheet has finished growing, and again once a toast's room, which
        // springs past its height, has settled. That last one only nudges a field still in view: a scroll with VoiceOver
        // doesn't say it is a person's, and one that took the field away in the meantime stands.
        showsField = Task { @MainActor in
            for wait in [100, 500, 600] {
                try? await Task.sleep(for: .milliseconds(wait))
                if Task.isCancelled { return }
                #if os(macOS)
                if wait == 600, !surface.showsFocusedField() { continue }
                surface.showFocusedField()
                #else
                if wait == 600, !scrollHost.showsFocusedField() { continue }
                placeField()
                #endif
            }
            showsField = nil
        }
    }

    #if os(iOS) || os(visionOS)
    /// Brings the field being typed in into view when it isn't: as the sheet follows the keyboard, or just far enough when
    /// its toasts leave little room.
    private func placeField() {
        guard !dialogHasFocus else { return }
        if followsKeyboard, wholeSheetScrolls, !toastsScroll {
            scrollHost.keepFocusedFieldInView(animated: !reduceMotion, onlyIfHidden: true)
        } else {
            scrollHost.showFocusedField(animated: !reduceMotion)
        }
    }

    /// Whether the field being typed in is in a dialog over the sheet, which keeps it in view itself.
    private var dialogHasFocus: Bool { dialogOpen && !scrollHost.hasFocusedField }

    private func tookFocus(_ field: Any?) {
        guard let field = field as? UIView else { return }
        guard scrollHost.holds(field) else {
            // The sheet stays where it is, also while the keyboard leaves after the dialog has closed.
            if dialogOpen {
                followsKeyboard = false
                dialogTookFocus = true
            }
            return
        }
        // Back in the sheet with the keyboard still up from the dialog: it follows as when the keyboard arrives.
        if dialogTookFocus, wholeSheetScrolls, room.bottom > OuroSheetMetrics.keyboardInset {
            followsKeyboard = true
            showField()
        }
        dialogTookFocus = false
        scrolledByHand = false
        if toastRoom > 0 { showField() }
    }

    /// Follows the line being typed as a note grows past its room: at once, and again once the new line is laid out.
    private func typed(_ field: Any?) {
        guard let field = field as? UITextView, scrollHost.holds(field) else { return }
        scrolledByHand = false
        // There the sheet follows what is typed by itself (``OuroSheetScrollHost/edited()``).
        guard !wholeSheetScrolls || toastsScroll || !scrollHost.steered else { return }
        placeField()
        showField()
    }
    #else
    private func typed(_ editor: Any?) {
        guard surface.isTyping(in: editor) else { return }
        surface.showFocusedField()
        showField()
    }
    #endif

    private func stopFollowingKeyboard() {
        followsKeyboard = false
        keyboardTail = 0
        #if os(iOS) || os(visionOS)
        scrollHost.tail = 0
        #endif
    }

    @State private var visible = false
    /// Whether a dialog presented inside the sheet is open, which then takes Escape.
    @State private var dialogOpen = false
    /// Whether a dialog over the sheet had the last field typed in.
    @State private var dialogTookFocus = false
    @State private var surface = OuroOpenSurface()

    /// The title, description and close button.
    private var headerRow: some View {
        let p = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.ouroHeading(.title2, weight: 700, in: theme))
                    .foregroundStyle(Color(p.title))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(VisuallyHidden(hidden: hideTitle))
                    .background { lineProbe(.title) }
                if let description {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(Color(p.description))
                        .fixedSize(horizontal: false, vertical: true)
                        .background { lineProbe(.detail) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: surface.escape) {
                // A round close button, a solid muted disc as on Apple's own opaque sheets (glass would not show on
                // an opaque surface); drawn smaller than its target, which stays the full size.
                // A fixed glyph: it stays inside its disc at every text size; the button's name is what VoiceOver
                // and Voice Control use.
                Image(systemName: "xmark")
                    .font(.system(size: OuroSheetMetrics.closeGlyph, weight: .semibold))
                    .foregroundStyle(Color(p.closeMark))
                    .frame(width: OuroSheetMetrics.closeDisc, height: OuroSheetMetrics.closeDisc)
                    .modifier(CloseDisc(fill: Color(p.closeFill)))
                    .frame(width: OuroSheetMetrics.closeTarget, height: OuroSheetMetrics.closeTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.ouroPress)
            .ouroReturnPresses(surface.escape)
            .accessibilityLabel(closeLabel)
            .accessibilityIdentifier(OuroSheetMetrics.closeIdentifier)
            // Escape, or Command-period, closes it wherever focus is, or with none.
            .keyboardShortcut(dialogOpen ? nil : .cancelAction)
            // Drawn at the top, read last: after the content and the actions, as web's is.
            .accessibilitySortPriority(-1)
            // The disc's edge 17 points in from the sheet's, where iOS 26 sets its own.
            .padding(.trailing, -4)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header = $0 }
    }

    /// A probe behind the title or description, through which the keyboard scroll keeps the top edge between lines.
    @ViewBuilder private func lineProbe(_ role: LineRole) -> some View {
        #if os(iOS) || os(visionOS)
        OuroSheetScrollProbe(host: scrollHost, role: role == .title ? .title : .detail)
        #endif
    }
    private enum LineRole { case title, detail }

    /// The caller's content, on the layout margins.
    private var bodyContent: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
    }

    /// The actions row, when there is a footer.
    @ViewBuilder private var actionsRow: some View {
        if Footer.self != EmptyView.self {
            VStack(spacing: 10) { footer() }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
    }

    /// The header, body and actions.
    @ViewBuilder private var layout: some View {
        #if os(macOS)
        // macOS has no accessibility text sizes or on-screen keyboard: the title and actions stay put, the body scrolls.
        VStack(alignment: .leading, spacing: 0) {
            headerRow
            toastSpace
            ScrollView { bodyContent }
                .scrollBounceBehavior(.basedOnSize)
                .onScrollPhaseChange { _, phase in followScroll(phase) }
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, h in bodyHeight = h }
            actionsRow
        }
        #else
        // At the accessibility sizes the whole sheet scrolls, title and actions too, so with the keyboard up nothing is
        // squeezed or pushed past the top of the screen; as the keyboard arrives, the field being typed in comes into
        // view, and the actions under it too when they fit, never cut by the keyboard's edge (VoiceOver still reads the words above first). Below those sizes the
        // title and actions stay put and only the body scrolls. The same views either way, only what scrolls changes,
        // so nothing is rebuilt when the text size changes.
        let _ = scrollHost.toasts = .init(room: wholeSheetScrolls || toastsScroll ? toastRoom : 0, lead: toastsLead, scroll: toastsScroll)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if wholeSheetScrolls { toastSpace }
                headerRow
                if !wholeSheetScrolls { toastSpace }
                // `scrollDisabled` reaches every scroll view inside it: one of the app's own in the body still scrolls.
                ScrollView { bodyContent.environment(\.ouroSheetScroll, scrollHost).scrollDisabled(false) }
                    .scrollBounceBehavior(.basedOnSize)
                    // At its full height when the whole sheet scrolls.
                    .scrollDisabled(wholeSheetScrolls)
                    .onScrollPhaseChange { _, phase in followScroll(phase) }
                    .fixedSize(horizontal: false, vertical: wholeSheetScrolls)
                    // With no actions under it, the body is drawn on down to the sheet's own bottom edge, as in Apple's
                    // sheets: words being scrolled leave past the home indicator instead of being cut above a bare strip.
                    // It still comes to rest above the indicator, and is still cut under the title.
                    .scrollClipDisabled(Footer.self == EmptyView.self)
                    .clipShape(OuroSheetBodyEdge(below: Footer.self == EmptyView.self ? restingBottom : 0))
                    // A sheet without detents fits its content: header, body and actions row, measured as laid out.
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, h in bodyHeight = h }
                actionsRow
                    .background { OuroSheetScrollProbe(host: scrollHost, role: .actions) }
                if keyboardTail > 0 {
                    Color.clear.frame(height: keyboardTail).accessibilityHidden(true)
                        .background { OuroSheetScrollProbe(host: scrollHost, role: .tail) }
                }
            }
            // Below the accessibility sizes, exactly the room the sheet shows, above the keyboard when it is up: the
            // title and actions stay put and the body scrolls between them.
            .frame(height: wholeSheetScrolls || shown == 0 ? nil : toastsScroll ? roomNeeded : shown)
            .background { OuroSheetScrollProbe(host: scrollHost) }
        }
        .scrollDisabled(!wholeSheetScrolls && !toastsScroll)
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.top, for: .initialOffset)
        // A scroll view keeps its size as the keyboard arrives and insets its content instead; the room shown is its
        // height less those insets.
        .onScrollGeometryChange(for: SheetRoom.self) { g in
            SheetRoom(container: g.containerSize.height, top: g.contentInsets.top, bottom: g.contentInsets.bottom,
                      offset: toastsScroll ? g.contentOffset.y + g.contentInsets.top : nil)
        } action: { was, now in
            room = now
            // A person's scroll moves the toasts away; the sheet's own, to the field being typed in, leaves them. A
            // scroll with VoiceOver or Switch Control doesn't say it is a person's.
            if scrolling || UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning, was.offset != nil, now.offset != nil {
                let past = pastToasts(now.offset)
                toastsHidden = min(max(0, toastsHidden + past - pastToasts(was.offset)), past, toastRoom)
            }
            if now.bottom <= OuroSheetMetrics.keyboardInset { restingBottom = now.bottom }
        }
        .background {
            OuroSheetKeyboardEdge { cover in
                keyboardCover = cover
                scrollHost.keyboardCover = cover
                // The keyboard's real cover can settle after its inset does: place the sheet again by it.
                if followsKeyboard, wholeSheetScrolls { scrollHost.keepFocusedFieldInView(animated: !reduceMotion) }
            }
        }
        // At the accessibility sizes, as the keyboard arrives, the whole sheet scrolls as far toward its actions as
        // keeps the field being typed in wholly in view (`OuroSheetMetrics.keyboardOffset`), and keeps doing so as the
        // room changes size (a taller keyboard, a narrower window). What someone types moves it only when the field no longer
        // shows, until they scroll it themselves. Lines the app adds move it only when they push the field out of view; a field's new error is followed by the field. iOS 27
        // keeps the offset as the keyboard's inset arrives, and iOS 26's bottom anchor went to the end whatever field
        // had focus, so the sheet places itself.
        .onScrollGeometryChange(for: KeyboardRoom.self) { g in
            KeyboardRoom(up: g.contentInsets.bottom > OuroSheetMetrics.keyboardInset,
                         content: g.contentSize.height.rounded(), width: g.containerSize.width.rounded(),
                         keys: g.contentInsets.bottom.rounded(), room: (g.containerSize.height - g.contentInsets.bottom).rounded())
        } action: { was, now in
            // However the room changed, with the keyboard or a turn, the field stays clear of toasts already up.
            if now.up, toastRoom > 0, !scrolledByHand { showField() }
            guard now.up, wholeSheetScrolls else { return stopFollowingKeyboard() }
            if !was.up { followsKeyboard = !dialogHasFocus }
            let hasNewRoom = scrollHost.hasNewRoom(arrived: !was.up, resized: was.width != now.width || was.keys != now.keys,
                                                   room: was.room != now.room, content: was.content != now.content)
            guard followsKeyboard else { return }
            guard hasNewRoom || scrollHost.resizedByPerson else { return scrollHost.contentChanged(animated: !reduceMotion) }
            Task { @MainActor in scrollHost.keepFocusedFieldInView(animated: !reduceMotion, onlyIfHidden: !hasNewRoom) }
        }
        // With the keyboard still up: back at an ordinary size the sheet is fitted again, and a tail would squeeze it;
        // at an accessibility size again, it follows the field as when the keyboard arrived.
        .onChange(of: wholeSheetScrolls) { _, scrolls in
            scrollHost.whole = scrolls
            if scrolls { followsKeyboard = !dialogHasFocus && room.bottom > OuroSheetMetrics.keyboardInset } else { stopFollowingKeyboard() }
        }
        .onChange(of: typeSize) { scrollHost.changed = .now }
        .onScrollPhaseChange { _, phase in
            followScroll(phase)
            guard phase == .interacting else { return }
            scrollHost.scrolledByPerson = room.bottom > OuroSheetMetrics.keyboardInset
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { tookFocus($0.object) }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { tookFocus($0.object) }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { typed($0.object) }
        .onChange(of: toastsScroll) { _, scroll in if !scroll { toastsHidden = 0 } }
        .onAppear {
            scrollHost.whole = wholeSheetScrolls
            scrollHost.onTail = { keyboardTail = $0 }
            scrollHost.onToastsHide = { height in
                withAnimation(OuroMotion.animation(.layout, reduceMotion: reduceMotion)) { toastsHidden = max(toastsHidden, height) }
            }
            scrollHost.onScroll = {
                scrolledByHand = true
                showsField?.cancel()
                showsField = nil
                guard scrollHost.follows else { return }
                followsKeyboard = false
                scrollHost.follows = false
                scrollHost.scrolledByPerson = true
            }
            // Typing, or going to another field, brings the sheet back to what is being typed.
            scrollHost.onEdit = {
                guard room.bottom > OuroSheetMetrics.keyboardInset else { return false }
                followsKeyboard = true
                scrolledByHand = false
                return true
            }
        }
        .onChange(of: followsKeyboard) { _, follows in
            scrollHost.follows = follows
            if follows { scrollHost.scrolledByPerson = false }
        }
        #endif
    }

    var body: some View {
        let p = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let _ = surface.close = close
        layout
        .modifier(OuroDialogSheetStage())
        .onPreferenceChange(OuroDialogOpenKey.self) { [dialogOpen = $dialogOpen] in dialogOpen.wrappedValue = $0 }
        #if !os(macOS)
        // A container the audit helper can find; on macOS it would add a group VoiceOver has to enter, and nothing
        // there is scaled.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(OuroSheetMetrics.accessibilityIdentifier)
        #endif
        #if os(macOS)
        // macOS has no detents and sizes a sheet to its content's ideal size, which a ScrollView doesn't give.
        .frame(minWidth: 360, minHeight: min(fittedHeight, 640))
        #endif
        // Toasts sent while the sheet is open show above it, not behind it, in the room the layout leaves them.
        .modifier(OuroToastHost(below: toastsBelow, onRoom: leaveRoom, onArrival: toastArrived))
        .modifier(SheetPlacement(bookHeight: bookPage.map { OuroSheetMetrics.bookHeight(detents, fitted: fittedHeight, page: $0) },
                                 detents: restingDetents, surface: Color(p.surface),
                                 rim: Color(p.title).opacity(OuroSheetMetrics.rimOpacity(scheme: scheme))))
        .opacity(visible || !reduceMotion ? 1 : 0)
        .onAppear { withAnimation(OuroMotion.animation(.base, reduceMotion: reduceMotion)) { visible = true } }
        .ouroWindow(of: surface)
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { typed($0.object) }
        #endif
        .onAppear { surface.open() }
    }
}

/// Where a sheet's scrolling body is cut: at its own top and sides, and `below` its bottom.
struct OuroSheetBodyEdge: Shape {
    var below: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + max(0, below)))
    }
}

private struct VisuallyHidden: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        if hidden {
            content.frame(width: 1, height: 1).clipped().opacity(0.011)
        } else {
            content
        }
    }
}

/// The close button's disc: the theme's muted fill.
private struct CloseDisc: ViewModifier {
    let fill: Color
    func body(content: Content) -> some View {
        content.background(fill, in: Circle())
    }
}

/// Whether the keyboard is up, and the heights a sheet's whole-sheet scroll view keeps its end in view across.
/// A scroll view's height and its top and bottom insets.
private struct SheetRoom: Equatable {
    var container: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    /// How far it is scrolled, followed only while its toasts can scroll with it.
    var offset: CGFloat?
}

private struct KeyboardRoom: Equatable {
    var up: Bool
    var content: CGFloat
    var width: CGFloat
    var keys: CGFloat
    var room: CGFloat
}

/// Where the sheet rests. As a system sheet: at its detents, on the theme's surface. On a book's page, drawn by the
/// fold reader: at its height there, on the same surface with a continuous corner, its rim and a shadow of its own.
private struct SheetPlacement: ViewModifier {
    let bookHeight: CGFloat?
    let detents: Set<PresentationDetent>
    let surface: Color
    let rim: Color
    func body(content: Content) -> some View {
        if let bookHeight {
            let shape = RoundedRectangle(cornerRadius: OuroSheetMetrics.bookCornerRadius, style: .continuous)
            content
                .frame(height: bookHeight)
                .background(surface, in: shape)
                .overlay { shape.strokeBorder(rim, lineWidth: OuroSheetMetrics.rimWidth).allowsHitTesting(false) }
                .clipShape(shape)
                .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        } else {
            content
                .presentationDetents(detents)
                .presentationDragIndicator(OuroSheetMetrics.showsGrabber(detents: detents) ? .visible : .hidden)
                .modifier(SheetBackground(surface: surface, rim: rim))
        }
    }
}

/// The theme's surface behind the sheet, on iOS 26 too: the sheet's text and the components in it are made readable
/// on that surface (`contrast.text`), and a theme's surface is not the system sheet's glass. iOS 26 still floats a
/// partial sheet and rounds it.
private struct SheetBackground: ViewModifier {
    let surface: Color
    let rim: Color
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            // The sheet's own corners, from its container, so the rim follows the shape iOS draws; stroked double and clipped,
                // so the half inside shows.
            content.presentationBackground {
                surface.overlay { ConcentricRectangle().stroke(rim, lineWidth: OuroSheetMetrics.rimWidth * 2).clipShape(ConcentricRectangle()) }
            }
        } else {
            content.presentationBackground(surface)
        }
    }
}

#if os(iOS) || os(visionOS)
import UIKit

/// The UIKit scroll view under a sheet's whole-sheet `ScrollView`, found from a probe view inside its content.
@MainActor final class OuroSheetScrollHost {
    weak var probe: UIView?
    /// A probe in the actions row, so the keyboard's edge can be kept from cutting through it.
    weak var actions: UIView?
    /// Probes behind the title and the description, so the top edge can be kept to the gaps between their lines.
    weak var title: UIView?
    weak var detail: UIView?
    /// How much of the sheet the keyboard really covers (``OuroSheetKeyboardEdge``), when measured.
    var keyboardCover: CGFloat?
    /// The room the sheet's toasts take while the whole sheet scrolls under them, what sits above that room, and
    /// whether they can scroll away with it.
    struct Toasts {
        var room: CGFloat = 0
        var lead: CGFloat = 0
        var scroll = false
    }
    var toasts = Toasts()
    /// Asks for this much of the toasts to move off the top, where they and the field being typed in don't both fit.
    var onToastsHide: (CGFloat) -> Void = { _ in }
    /// The room added after the actions so the sheet can scroll to an offset past its end, and how to ask for it.
    var tail: CGFloat = 0
    var onTail: (CGFloat) -> Void = { _ in }
    /// A probe behind the tail, so the content is measured without the tail it has laid out, not the one asked for.
    weak var tailView: UIView?
    private var animates = true

    /// Whether the sheet still follows the keyboard: once someone scrolls, it stays where they put it until they type
    /// or go to another field.
    var follows = false
    /// When someone last typed in it, went to a field or chose another text size.
    var changed: ContinuousClock.Instant?
    /// Whether a new height of the content comes from that, and not from the app.
    var resizedByPerson: Bool { changed.map { ContinuousClock.now - $0 < .seconds(1) } ?? false }
    /// When the keyboard arrived, or the window or the keyboard changed size; and when the content did.
    private var placedAt: ContinuousClock.Instant?
    private var grewAt: ContinuousClock.Instant?

    /// Whether the sheet has a new room to be placed in. A sheet without detents is as tall as its content, so lines the app
    /// adds give it another room too, at once or as it grows: they leave it where it is.
    func hasNewRoom(arrived: Bool, resized: Bool, room: Bool, content: Bool, at now: ContinuousClock.Instant = .now) -> Bool {
        if arrived || resized { placedAt = now }
        if content { grewAt = now }
        func lately(_ time: ContinuousClock.Instant?) -> Bool { time.map { $0.duration(to: now) < .seconds(1) } ?? false }
        // The sheet takes its height for the keyboard, and the room after its actions, a moment after it arrives.
        return arrived || resized || room && (lately(placedAt) || !lately(grewAt))
    }

    /// Whether they have scrolled it since, with the keyboard up.
    var scrolledByPerson = false
    /// Whether the whole sheet scrolls, so this has a scroll view to place.
    var whole = false
    /// The person scrolled something around the field in the sheet, with the keyboard up: nothing brings it back until
    /// they type or go to another field.
    var onScroll: () -> Void = {}
    /// Asks the sheet to follow the keyboard again; false when none is up.
    var onEdit: () -> Bool = { false }

    /// The sheet's own scroll view, while the whole sheet scrolls: at the accessibility sizes, or with its toasts.
    var scroll: UIScrollView? { whole || toasts.scroll ? probe?.enclosingScrollView : nil }

    /// Whether the keyboard covers enough of the sheet for the sheet to place itself. Over less than that, as on an iPad's
    /// form sheet, a field in it scrolls it as it would a page.
    var steered: Bool { scroll.map { $0.adjustedContentInset.bottom > OuroSheetMetrics.keyboardInset } ?? false }

    /// The person typed in a field in the sheet, or went to one.
    func edited() {
        guard scroll != nil, onEdit() else { return }
        follows = true
        scrolledByPerson = false
        changed = .now
        Task { @MainActor [weak self] in
            // Again once the system's own scroll to the line of text has had time to finish.
            for wait in [0, 350] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let self, self.follows else { return }
                self.keepFocusedFieldInView(animated: self.animates, onlyIfHidden: true)
            }
        }
    }

    /// The field that had the keyboard when the sheet was last placed, and where its top was in the sheet's content.
    private var placedField: (input: ObjectIdentifier, top: CGFloat)?

    private func top(of input: UIView, in scroll: UIScrollView) -> (input: ObjectIdentifier, top: CGFloat) {
        (ObjectIdentifier(input), Self.shown(input, in: scroll).field.lowerBound)
    }

    /// The app changed what is in the sheet. What it put above the field can have pushed the field under the keyboard; what it
    /// put in the field or below it can't have moved the field, and leaves the sheet where it is.
    func contentChanged(animated: Bool) {
        Task { @MainActor [weak self] in
            // A sheet that can still grow makes room for the new lines itself.
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, self.follows, let scroll = self.scroll, let input = scroll.ouroFirstResponder, let was = self.placedField else { return }
            let now = self.top(of: input, in: scroll)
            guard now.input == was.input, abs(now.top - was.top) > 0.5 else { return }
            self.keepFocusedFieldInView(animated: animated, onlyIfHidden: true)
        }
    }

    /// The tail has been laid out at a new height: place the sheet now that the content holds it.
    func tailLaidOut() {
        guard tail > 0, follows, !toasts.scroll else { return }
        DispatchQueue.main.async { [weak self] in self.map { $0.keepFocusedFieldInView(animated: $0.animates) } }
    }

    /// Scrolls as far toward the end as keeps the focused field in view, cutting through neither words nor the actions
    /// (``OuroSheetMetrics/keyboardOffset``). With `onlyIfHidden`, a sheet that already shows what is being typed stays
    /// where it is, so it holds still from key to key.
    func keepFocusedFieldInView(animated: Bool, onlyIfHidden: Bool = false) {
        animates = animated
        // Toasts that scroll with the sheet leave too little room to place it by its actions.
        if toasts.scroll { return showFocusedField(animated: animated) }
        guard let scroll = probe?.enclosingScrollView else { return }
        placedField = scroll.ouroFirstResponder.map { top(of: $0, in: scroll) }
        // A tail asked for but not laid out yet: wait for it (``tailLaidOut()``), as the content's size is stale.
        let laidTail = tailView.flatMap { $0.window == nil ? nil : $0.bounds.height } ?? 0
        guard abs(laidTail - tail) <= 0.5 else { return }
        let inset = scroll.adjustedContentInset, topInset = inset.top + toasts.room
        let bottom = covered(scroll)
        let viewport = scroll.bounds.height, offset = scroll.contentOffset.y + scroll.ouroLeft
        #if os(iOS)
        if let room = OuroKeyboardRoom.RoomView.current, room.isDescendant(of: scroll) { room.revealInside(scroll) }
        #endif
        var field: CGRect?
        if let shown = scroll.ouroFirstResponder.map({ Self.shown($0, in: scroll) }) {
            let room = viewport - topInset - bottom, kept = shown.kept(in: room - OuroSheetMetrics.keyboardFieldMargin)
            let top = offset + topInset
            let inView = kept.lowerBound >= top - 0.5 && kept.upperBound <= top + room + 0.5
            // A field too tall for the room has no one place to be, and each new line would move the sheet.
            if inView, onlyIfHidden || (shown.field.upperBound - shown.field.lowerBound > room) { return }
            field = CGRect(x: 0, y: kept.lowerBound, width: scroll.bounds.width, height: kept.upperBound - kept.lowerBound)
        }
        let actionsFrame = actions.map { $0.convert($0.bounds, to: scroll) }
        // The header's words, and the gaps between their lines: each text's height over its font's line height.
        var words: CGRect?
        var stops: [CGFloat] = []
        for (view, style) in [(title, UIFont.TextStyle.title2), (detail, .subheadline)] {
            guard let view, view.bounds.height > 0 else { continue }
            let frame = view.convert(view.bounds, to: scroll)
            words = words.map { $0.union(frame) } ?? frame
            let line = UIFont.preferredFont(forTextStyle: style, compatibleWith: view.traitCollection).lineHeight
            let lines = max(1, (frame.height / line).rounded())
            stops += (0...Int(lines)).map { frame.minY + CGFloat($0) * frame.height / lines }
        }
        let content = scroll.contentSize.height - laidTail
        let y = max(-inset.top, OuroSheetMetrics.keyboardOffset(field: field, actions: actionsFrame.map { $0.minY...$0.maxY },
                                                header: words.map { $0.minY...$0.maxY }, stops: stops,
                                                contentHeight: content, viewport: viewport, topInset: topInset,
                                                bottomInset: bottom))
        // Past the end, the content grows to hold it first, and the sheet comes back here once it has (SwiftUI put a
        // scroll begun before the content grew back at the top).
        let needed = max(0, (y - (content + bottom - viewport)).rounded(.up))
        if abs(needed - tail) > 0.5 {
            tail = needed
            onTail(needed)
            return
        }
        guard abs(offset - y) > 0.5 else { return }
        scroll.ouroScroll(toY: y, animated: animated)
    }

    /// The keyboard's inset, capped at what it covers: iOS 27 insets a sheet it has lifted clear of the keyboard.
    private func covered(_ scroll: UIScrollView) -> CGFloat {
        let inset = scroll.adjustedContentInset.bottom
        return min(inset, keyboardCover.map { max($0, scroll.safeAreaInsets.bottom) } ?? inset)
    }

    /// The scroll view of the whole sheet, whether it scrolls now or not.
    private var sheet: UIScrollView? {
        var above = probe?.superview
        while let view = above, !(view is UIScrollView) { above = view.superview }
        return above as? UIScrollView
    }

    var hasFocusedField: Bool { sheet?.ouroFirstResponder != nil }

    func holds(_ field: UIView) -> Bool { sheet.map { field.isDescendant(of: $0) } ?? false }

    /// The scroll views around `field` that scroll, the nearest first and the whole sheet's last.
    private func scrolls(around field: UIView, in sheet: UIScrollView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        var next = field.superview
        while let view = next {
            if let scroll = view as? UIScrollView, scroll.isScrollEnabled, !(scroll is UITextView) { found.append(scroll) }
            next = view === sheet ? nil : view.superview
        }
        return found
    }

    /// Whether the line being typed is in view.
    func showsFocusedField() -> Bool {
        guard let sheet, let field = sheet.ouroFirstResponder else { return false }
        return scrolls(around: field, in: sheet).allSatisfy { scroll in
            let line = field.convert(OuroFieldShown.line(in: field), to: scroll).midY
            let bottom = scroll === sheet ? covered(scroll) : scroll.adjustedContentInset.bottom
            return line >= scroll.bounds.minY + scroll.adjustedContentInset.top && line <= scroll.bounds.maxY - bottom
        }
    }

    /// Scrolls just enough to bring the field being typed in back into view, if any is, or as much of it as fits with the
    /// line being typed (``OuroFieldShown/kept(in:)``): the body, then the whole sheet when that scrolls, clear of the
    /// toasts and the keyboard.
    func showFocusedField(animated: Bool) {
        guard let sheet, let field = sheet.ouroFirstResponder else { return }
        sheet.layoutIfNeeded()
        for scroll in scrolls(around: field, in: sheet) {
            let isSheet = scroll === sheet
            let inset = scroll.adjustedContentInset
            let bottom = isSheet ? covered(scroll) : inset.bottom
            // A field keeps itself 8 points above the keyboard too (``OuroKeyboardRoom``), so the two agree on where it goes.
            // A body in a sheet that doesn't scroll can end at the keyboard, or a little above it.
            var gap: CGFloat = isSheet ? 8 : 0
            if !isSheet, !sheet.isScrollEnabled {
                let edge = scroll.convert(CGPoint(x: 0, y: scroll.bounds.maxY - bottom), to: sheet).y
                gap = min(8, max(0, edge - (sheet.bounds.maxY - covered(sheet) - 8)))
            }
            let fits = scroll.bounds.height - inset.top - bottom - gap
            let kept = Self.shown(field, in: scroll).kept(in: fits)
            let spare = max(0, fits - (kept.upperBound - kept.lowerBound))
            let below = gap + min(8 - gap, spare / 2)
            let above = min(8, spare - (below - gap))
            let cover = isSheet ? min(toasts.room, spare - above) : 0
            let was = scroll.contentOffset.y + scroll.ouroLeft
            var y = max(was, kept.upperBound + below - (scroll.bounds.height - bottom))
            y = min(y, kept.lowerBound - above - inset.top - cover)
            y = max(-inset.top, min(y, scroll.contentSize.height + bottom - scroll.bounds.height))
            if isSheet, toasts.scroll, y + inset.top > toasts.lead {
                let over = toasts.room - (kept.lowerBound - above - y - inset.top)
                if over > 0.5 { onToastsHide(over) }
            }
            if abs(y - was) > 0.5 { scroll.ouroScroll(toY: y, animated: animated) }
        }
    }

    /// What has to show of the field being typed in, in the scroll view's coordinates: of an Ouro field, its box and its
    /// words too.
    private static func shown(_ input: UIView, in scroll: UIScrollView) -> OuroFieldShown {
        #if os(iOS)
        if let room = OuroKeyboardRoom.RoomView.current, room.isDescendant(of: scroll) {
            let shown = room.shown(in: scroll), middle = input.convert(CGPoint(x: input.bounds.midX, y: input.bounds.midY), to: scroll).y
            if shown.field.contains(middle) { return shown }
        }
        #endif
        // Where it will be once the scroll views between them have come to rest.
        let rise = input.ouroRise(below: scroll)
        let all = input.convert(input.bounds, to: scroll).offsetBy(dx: 0, dy: -rise).ouroHeights
        let line = input.convert(OuroFieldShown.line(in: input), to: scroll).offsetBy(dx: 0, dy: -rise).ouroHeights
        return OuroFieldShown(line: line, box: all, field: all)
    }
}

private extension UIView {
    /// The nearest scroll view that scrolls, above this view.
    var enclosingScrollView: UIScrollView? {
        var view = superview
        while let v = view {
            if let scroll = v as? UIScrollView, scroll.isScrollEnabled, !(v is UITextView) { return scroll }
            view = v.superview
        }
        return nil
    }
}

/// An empty view in a sheet's scrolling content, through which its host finds the scroll view.
private struct OuroSheetScrollProbe: UIViewRepresentable {
    let host: OuroSheetScrollHost
    enum Role { case content, actions, title, detail, tail }
    /// What it sits behind: the whole content, the actions row, the title, the description or the keyboard's tail.
    var role = Role.content
    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        updateUIView(view, context: context)
        return view
    }
    func updateUIView(_ view: ProbeView, context: Context) {
        switch role {
        case .content:
            host.probe = view
            view.onEdit = { [weak host] input in
                if let scroll = host?.scroll, input.isDescendant(of: scroll) { host?.edited() }
            }
        case .actions: host.actions = view
        case .title: host.title = view
        case .detail: host.detail = view
        case .tail:
            host.tailView = view
            view.onResize = { [weak host] in host?.tailLaidOut() }
        }
    }

    final class ProbeView: UIView {
        var onResize: (() -> Void)?
        /// Someone typed in this text input, or went to it.
        var onEdit: ((UIView) -> Void)? {
            didSet {
                guard oldValue == nil else { return }
                // UIKit posts these for a person's edits, never for text the app sets.
                for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification,
                             UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(edited), name: name, object: nil)
                }
            }
        }
        @objc private func edited(_ note: Notification) { (note.object as? UIView).map { onEdit?($0) } }
        private var height: CGFloat = 0
        override func layoutSubviews() {
            super.layoutSubviews()
            guard abs(bounds.height - height) > 0.5 else { return }
            height = bounds.height
            onResize?()
        }
    }
}
/// A view the size of the sheet's scroll view that measures how much of it the keyboard covers, with UIKit's keyboard
/// layout guide, which follows the keyboard and the sheet wherever either moves.
private struct OuroSheetKeyboardEdge: UIViewRepresentable {
    let onCover: (CGFloat) -> Void
    func makeUIView(context: Context) -> EdgeView { EdgeView() }
    func updateUIView(_ view: EdgeView, context: Context) { view.onCover = onCover }

    final class EdgeView: UIView {
        var onCover: (CGFloat) -> Void = { _ in }
        private let edge = UIView()
        private var last: CGFloat = -1

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            edge.isUserInteractionEnabled = false
            edge.translatesAutoresizingMaskIntoConstraints = false
            addSubview(edge)
            NSLayoutConstraint.activate([
                edge.topAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
                edge.leadingAnchor.constraint(equalTo: leadingAnchor),
                edge.widthAnchor.constraint(equalToConstant: 1),
                edge.heightAnchor.constraint(equalToConstant: 1),
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            let cover = max(0, bounds.height - edge.frame.minY)
            guard abs(cover - last) > 0.5 else { return }
            last = cover
            DispatchQueue.main.async { [onCover] in onCover(cover) }
        }
    }
}
#endif
