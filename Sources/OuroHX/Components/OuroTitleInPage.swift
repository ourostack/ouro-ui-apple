public import SwiftUI

/// The heading a page shows below its bar, if it shows one. One for each page with `ouroTitleInPage(_:)`.
@MainActor @Observable final class OuroPageTitlePlace {
    nonisolated static let space = "ouro.titleInPage"
    /// Nil until a heading says it is in view: a `List` or a lazy stack doesn't build a heading that is off screen, and
    /// the bar must then keep the title.
    var headingInView: UUID?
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
    /// - The heading is an ``OuroPageHeader`` at level 1, or your own view with `ouroPageTitle()`. While
    ///   the page has none, or a `List` or lazy stack hasn't built it, the bar keeps the title.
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
            .toolbar(removing: isOn && place.headingInView != nil ? .title : nil)
        #else
        content
        #endif
    }
}

struct OuroReportsTitlePlace: ViewModifier {
    var isPageTitle = true
    @Environment(\.ouroPageTitlePlace) private var place
    @State private var id = UUID()
    /// Nil outside the page.
    @State private var isUnderBar: Bool?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool?.self) { heading in
                // A sheet opened from the page inherits its environment but isn't in its space: its header says nothing.
                guard heading.bounds(of: .named(OuroPageTitlePlace.space)) != nil else { return nil }
                return heading.frame(in: .named(OuroPageTitlePlace.space)).maxY <= 0
            } action: {
                isUnderBar = $0
                report($0)
            }
            // Coming back from a pushed page, the heading appears where it was, so its geometry reports no change.
            .onAppear { report(isUnderBar) }
            .onDisappear { report(nil) }
    }

    private func report(_ isUnderBar: Bool?) {
        guard isPageTitle, let place else { return }
        if isUnderBar == false {
            place.headingInView = id
        } else if place.headingInView == id {
            place.headingInView = nil
        }
    }
}
