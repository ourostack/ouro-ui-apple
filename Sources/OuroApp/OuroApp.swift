import OuroA2UI
import OuroHX
import SwiftUI

/// The screen of an app whose behaviour is shared code: what ``OuroAppHost`` was last given, or the app's own page when it has none.
///
/// ```swift
/// WindowGroup {
///     OuroApp(host) { screen in
///         ListScreen(screen: screen)
///     } fallback: { page in
///         FallbackPage(page: page)
///     }
/// }
/// ```
///
/// Two windows can show one host. They show the same screen.
public struct OuroApp<Screen: View, Fallback: View>: View {
    private let host: OuroAppHost
    private let screen: (OuroAppScreen) -> Screen
    private let fallback: (OuroAppFallbackPage) -> Fallback
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @ScaledMetric(relativeTo: .body) private var textSize = 100.0

    /// - Parameters:
    ///   - screen: Draws the tree, and sends what a person does to it.
    ///   - fallback: The app's page for when its screen can't show.
    public init(_ host: OuroAppHost, @ViewBuilder screen: @escaping (OuroAppScreen) -> Screen,
                @ViewBuilder fallback: @escaping (OuroAppFallbackPage) -> Fallback) {
        self.host = host
        self.screen = screen
        self.fallback = fallback
    }

    public var body: some View {
        page
            .onChange(of: look, initial: true) { _, now in
                host.update(textSize: now.textSize, reducedMotion: now.reducedMotion)
            }
            .ouroHinge(Binding { .none } set: { host.hingeIs($0) })
            .onAppear { host.appeared() }
            .onOpenURL { host.open($0) }
    }

    @ViewBuilder private var page: some View {
        if let reason = host.fallback {
            fallback(OuroAppFallbackPage(reason: reason, carryOn: carryOn))
        } else if let tree = host.tree {
            screen(shown(tree))
        } else {
            Color.clear
        }
    }

    private struct Look: Equatable {
        var textSize: Double
        var reducedMotion: Bool
    }

    private var look: Look { Look(textSize: textSize / 100, reducedMotion: reducedMotion) }

    private var carryOn: (@MainActor () -> Void)? {
        guard host.canCarryOn else { return nil }
        return { [host] in host.carryOn() }
    }

    private func shown(_ tree: ComposedNode) -> OuroAppScreen {
        OuroAppScreen(tree: tree, focus: host.focus, refusals: host.refusals, covering: host.covering, answers: host.answers) { [weak host] event in
            host?.send(event, drawn: tree)
        }
    }
}

/// One screen to draw, and the way to answer it.
public struct OuroAppScreen {
    public let tree: ComposedNode
    /// Where the shared code last asked focus to go.
    public let focus: OuroAppFocus?
    /// How often each part has had an event refused. A part that sees its number change stops waiting and takes its words back.
    public let refusals: [String: Int]
    /// The app's own parts that cover the screen, when its rules are an ``OuroA2UI/OuroScreenCatalog``.
    let covering: Set<String>
    let answers: OuroScreenAnswers
    /// Sends what a person did to a part of this screen.
    public let send: @MainActor (OuroAppEvent) -> Void
}

/// What the app's own page needs to know.
public struct OuroAppFallbackPage {
    public let reason: OuroAppFallback
    /// Offer this when it's there: it carries on here, and asks the other copy of the app to let go.
    public let carryOn: (@MainActor () -> Void)?
}
