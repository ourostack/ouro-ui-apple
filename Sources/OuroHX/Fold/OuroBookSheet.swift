import SwiftUI
import os

/// One `.ouroSheet` that is open while the fold reader around it reads a book. A system sheet is centred on the
/// whole screen, across the fold, and cannot be moved to one side; so in a book the fold reader draws the sheet
/// itself, on the page that opened it (``OuroSheetMetrics/bookPage(_:presenter:)``).
@MainActor @Observable final class OuroBookSheetItem: Identifiable {
    /// The sheet's header, body and actions, for a page this many points tall.
    @ObservationIgnored var make: @MainActor (CGFloat) -> AnyView = { _ in AnyView(EmptyView()) }
    @ObservationIgnored var close: @MainActor () -> Void = {}
    /// What is around the view the sheet is attached to, which the sheet is given too, as a system sheet is.
    @ObservationIgnored let around = OSAllocatedUnfairLock(uncheckedState: EnvironmentValues())
    /// Whether the sheet's owner is on a book's page now. A class holds it so that a closure SwiftUI kept from an
    /// earlier draw (a system sheet's binding, as that sheet is withdrawn for the page) reads what is true now.
    @ObservationIgnored var onPage = false
    /// Whether the view that owns the sheet has gone, its layout swapped for another. The system then takes its sheet
    /// away, which is not the person closing it: the same sheet in the new layout stays open.
    @ObservationIgnored var gone = false
    /// Whether another layout has the sheet open now.
    @ObservationIgnored var replaced = false
    #if os(iOS)
    @ObservationIgnored fileprivate weak var system: OuroSystemSheet.Controller?
    /// Goes up as the system sheet joins its window, when what is around it can first be asked.
    fileprivate var seated = 0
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
                .onTapGesture { item.close() }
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
        .accessibilityAction(.escape) { item.close() }
        .onAppear { withAnimation(OuroMotion.animation(.base, reduceMotion: reduceMotion)) { risen = true } }
    }
}

#if os(iOS)
import UIKit
@MainActor public var ouroProbe648 = ""

/// Behind a system sheet's content: finds the sheet, for ``OuroBookSheetItem/leaveIfReplaced()``.
struct OuroSystemSheet: UIViewControllerRepresentable {
    let item: OuroBookSheetItem

    func makeUIViewController(context: Context) -> Controller { Controller(item) }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private let item: OuroBookSheetItem

        init(_ item: OuroBookSheetItem) {
            self.item = item
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            item.system = self
            item.leaveIfReplaced()
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            item.seated += 1
        }

        private var sheet: UIViewController {
            var sheet: UIViewController = self
            while let parent = sheet.parent { sheet = parent }
            return sheet
        }

        /// The clock and the heights this sheet can rest at. Asked of the window, which reaches under the clock while the
        /// sheet is still below it; nil when nobody can say.
        fileprivate var clockRoom: OuroSheetMetrics.ClockRoom? {
            #if canImport(SwiftUICore, _version: 8.0.85)
            guard #available(iOS 27.1, *), let window = view.window, let detents = sheet.sheetPresentationController?.detents else { return nil }
            let height = window.bounds.height
            let covered = window.reservedRegions(kind: .occlusion, options: .includeInactive).map(\.frame).filter { $0.midY < height / 2 }
            guard let clock = covered.map(\.maxY).max() else { return nil }
            let safe = window.safeAreaInsets
            let most = Most(maximumDetentValue: height - safe.top - safe.bottom, containerTraitCollection: traitCollection)
            // A detent leaves out the safe area below it, which the sheet covers.
            let heights = detents.compactMap { $0.resolvedValue(in: most) }.map { $0 + safe.bottom }
            return OuroSheetMetrics.ClockRoom(window: height, clock: clock, heights: heights)
            #else
            return nil
            #endif
        }

        fileprivate func probe() -> String {
            #if canImport(SwiftUICore, _version: 8.0.85)
            guard #available(iOS 27.1, *) else { return "old" }
            func say(_ name: String, _ view: UIView?) -> String {
                guard let view else { return "\(name)=nil" }
                let all = view.reservedRegions(kind: .occlusion, options: .includeInactive).map { "\($0.frame) \($0.isActive)" }
                return "\(name)[\(type(of: view)) \(view.bounds) \(view.safeAreaInsets)]=\(all)"
            }
            let window = view.window, up = sheet.presentingViewController
            return [say("self", view), say("sheet", sheet.view), say("window", window), say("root", window?.rootViewController?.view),
                    say("presenter", up?.view), say("container", sheet.presentationController?.containerView),
                    "sheet=\(type(of: sheet)) spc=\(sheet.sheetPresentationController != nil) detents=\(sheet.sheetPresentationController?.detents.count ?? -1)",
                    "room=\(String(describing: clockRoom))"].joined(separator: "; ")
            #else
            return "sdk"
            #endif
        }

        private final class Most: NSObject, UISheetPresentationControllerDetentResolutionContext {
            let maximumDetentValue: CGFloat
            let containerTraitCollection: UITraitCollection

            init(maximumDetentValue: CGFloat, containerTraitCollection: UITraitCollection) {
                self.maximumDetentValue = maximumDetentValue
                self.containerTraitCollection = containerTraitCollection
            }
        }

        /// UIKit counts a sheet as still opening here, and won't dismiss it until the next turn of the run loop.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            Task { @MainActor [item] in item.leaveIfReplaced() }
        }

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
        transformEnvironment(\.self) { now in
            let now = now
            item.around.withLockUnchecked { $0 = now }
            Task { @MainActor in if item.onPage { item.tick &+= 1 } }
        }
    }

    /// Around a system sheet's content.
    @ViewBuilder func ouroSystemSheet(_ item: OuroBookSheetItem) -> some View {
        #if os(iOS)
        background(OuroSystemSheet(item: item).accessibilityHidden(true)).modifier(OuroEvenSides(item: item))
        #else
        self
        #endif
    }
}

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
        let around = sides.leading == sides.trailing ? nil : item.system?.clockRoom
        let even = sides.evens(besideClock: &besideClock, window: item.system?.view.window?.bounds.height, around: around)
        let now = sides.margins(even: even, around: around)
        ouroProbe648 += "\n# \(sides) even=\(even) now=\(String(describing: now)) system=\(item.system != nil) \(item.system?.probe() ?? "")"
        guard now != margins else { return }
        // Only a slide is animated: as wide before as after, so nothing wraps again on the way.
        let slides = margins != nil && margins?.total == now?.total
        withAnimation(slides ? OuroMotion.animation(.layout, reduceMotion: reduceMotion) : nil) { margins = now }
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
                    Color.clear
                        .onGeometryChange(for: OuroSheetMetrics.Sides.self) {
                            OuroSheetMetrics.Sides(insets, height: $0.size.height, bottom: $0.frame(in: .global).maxY,
                                                    occlusions: $0.ouroOcclusions)
                        } action: { sides = $0; judge() }
                        .ignoresSafeArea()
                }
            }
            .onChange(of: item.seated) { judge() }
    }
}
#endif
