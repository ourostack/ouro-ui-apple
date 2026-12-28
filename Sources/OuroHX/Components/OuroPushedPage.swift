import SwiftUI

/// Makes a page you push, so SwiftUI can't rebuild it without end as it opens.
///
///     .navigationDestination(for: Recipe.self) { recipe in
///         OuroPushedPage { RecipePage(recipe) }
///     }
///
/// A pushed page that has an `@Environment` itself, SwiftUI's own values and the app's model included, can be rebuilt
/// thousands of times while SwiftUI's background layout work is held up. So can one with an ``OuroKeptState`` or a
/// `@ScaledMetric`, which read the environment inside. This view reads nothing, and the page inside it can read what it
/// likes. Put the page's own modifiers inside too. It doesn't stop every stall: see <doc:Components>.
public struct OuroPushedPage<Page: View>: View {
    private let page: () -> Page

    public init(@ViewBuilder page: @escaping () -> Page) { self.page = page }

    public var body: some View { page() }
}
