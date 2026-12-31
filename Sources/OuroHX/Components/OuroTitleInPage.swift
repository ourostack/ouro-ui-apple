public import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The heading a page shows below its bar, if it shows one. One for each page with `ouroTitleInPage(_:)`.
@MainActor @Observable final class OuroPageTitlePlace {
    nonisolated static let space = "ouro.titleInPage"
    /// Nil until a heading says it is in view: a `List` or a lazy stack doesn't build a heading that is off screen, and
    /// the bar must then keep the title.
    var headingInView: ObjectIdentifier?
    #if os(iOS)
    /// In the page, so a heading can tell whether it is on the same screen.
    @ObservationIgnored weak var page: UIView?
    #endif
}

extension EnvironmentValues {
    @Entry var ouroPageTitlePlace: OuroPageTitlePlace? = nil
}

extension View {
    /// Makes the page's own heading its title: the navigation bar shows the title only once that heading has scrolled
    /// under it, as a large title collapses.
    ///
    /// The system's large title always starts at the bar's edge. A page narrower than its window, such as a centred
    /// column on an iPad, then has a title that starts to the left of everything under it. This keeps the title in the
    /// page's own column.
    ///
    /// ```swift
    /// ScrollView {
    ///     VStack(alignment: .leading) {
    ///         OuroPageHeader("Recipes")
    ///         RecipeRows()
    ///     }
    ///     .frame(maxWidth: 720)
    ///     .frame(maxWidth: .infinity)
    /// }
    /// .navigationTitle("Recipes")
    /// .navigationBarTitleDisplayMode(.inline)
    /// .ouroTitleInPage()
    /// ```
    ///
    /// - Keep `navigationTitle`: the bar shows it after the scroll, and the back button of a page opened from this one is
    ///   named by it.
    /// - The heading is an ``OuroPageHeader`` at level 1, or your own view with `ouroPageTitle()`. While the
    ///   page has none, or a `List` or lazy stack hasn't built it, the bar keeps the title.
    /// - `isOn` can change while the page is open, such as when an iPad turns, and the page keeps its state. While it is
    ///   off, the bar is the system's, so give the page the title display mode it should have then and leave out the
    ///   heading if the bar shows the title large.
    ///
    /// On a Mac the window keeps its title, and this does nothing.
    public func ouroTitleInPage(_ isOn: Bool = true) -> some View {
        modifier(OuroTitleInPage(isOn: isOn))
    }

    /// Makes this the heading that `ouroTitleInPage(_:)` hands over to the bar, for a heading you draw yourself.
    /// ``OuroPageHeader`` does it already. VoiceOver reads it as the page's heading (level 1).
    public func ouroPageTitle() -> some View {
        accessibilityAddTraits(.isHeader)
            .accessibilityHeading(.h1)
            .modifier(OuroReportsTitlePlace())
    }
}

private struct OuroTitleInPage: ViewModifier {
    let isOn: Bool
    @State private var place = OuroPageTitlePlace()

    func body(content: Content) -> some View {
        #if os(iOS)
        // Outside the scroll view, the page's frame starts under the bar, whatever the page scrolls with. The heading
        // reports while this is off too, so turning it on over a scrolled page is right at once.
        content
            .environment(\.ouroPageTitlePlace, place)
            .coordinateSpace(.named(OuroPageTitlePlace.space))
            .background { OuroTitlePageMarker(place: place).allowsHitTesting(false).accessibilityHidden(true) }
            .toolbar(removing: isOn && place.headingInView != nil ? .title : nil)
        #else
        content
        #endif
    }
}

struct OuroReportsTitlePlace: ViewModifier {
    var isPageTitle = true
    #if os(iOS)
    @Environment(\.ouroPageTitlePlace) private var place
    @State private var isUnderBar: Bool?
    /// A `List` keeps a removed row hidden in the window for its next one, so leaving the window isn't enough to tell.
    @State private var isShown = true
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .background {
                if isPageTitle, let place {
                    OuroTitleHeadingReader(place: place, isInView: isShown && isUnderBar == false)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: Bool.self) {
                $0.frame(in: .named(OuroPageTitlePlace.space)).maxY <= 0
            } action: { isUnderBar = $0 }
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
        #else
        content
        #endif
    }
}

#if os(iOS)
private struct OuroTitlePageMarker: UIViewRepresentable {
    let place: OuroPageTitlePlace

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        place.page = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { place.page = view }
}

/// Says when the heading is on the page's own screen, which the header of a sheet the page opened isn't, though it
/// inherits the page's environment.
private struct OuroTitleHeadingReader: UIViewRepresentable {
    let place: OuroPageTitlePlace
    let isInView: Bool

    func makeUIView(context: Context) -> Reader { Reader() }

    func updateUIView(_ view: Reader, context: Context) {
        view.place = place
        view.isInView = isInView
        view.setNeedsLayout()
    }

    static func dismantleUIView(_ view: Reader, coordinator: ()) { view.withdraw() }

    final class Reader: UIView {
        var place: OuroPageTitlePlace?
        var isInView = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { withdraw() } else { setNeedsLayout() }
        }

        /// Read in the layout pass, not in the middle of SwiftUI's own update, when its state mustn't change.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let place else { return }
            if window != nil, isInView, let screen, screen === place.page?.screen {
                if place.headingInView != ObjectIdentifier(self) { place.headingInView = ObjectIdentifier(self) }
            } else {
                withdraw()
            }
        }

        func withdraw() {
            if place?.headingInView == ObjectIdentifier(self) { place?.headingInView = nil }
        }
    }
}

extension UIView {
    /// The outermost view controller this view is in: a sheet's is not its page's.
    fileprivate var screen: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder, !(next is UIViewController) { responder = next.next }
        var controller = responder as? UIViewController
        while let parent = controller?.parent { controller = parent }
        return controller
    }
}
#endif
