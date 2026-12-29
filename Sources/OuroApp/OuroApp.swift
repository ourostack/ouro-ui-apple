import OuroA2UI
import SwiftUI

/// The screen of an app whose behaviour is shared code: what ``OuroAppHost`` was last given, or the app's own page when it has none.
///
/// ```swift
/// WindowGroup {
///     OuroApp(host) { screen in
///         ListScreen(screen)
///     } fallback: { page in
///         ProblemPage(page)
///     }
/// }
/// ```
///
/// Two windows can show one host. They show the same screen.
public struct OuroApp<Screen: View, Fallback: View>: View {
    private let host: OuroAppHost
    private let screen: (OuroAppScreen) -> Screen
    private let fallback: (OuroAppFallbackPage) -> Fallback
    @Environment(\.scenePhase) private var scenePhase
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
        Group {
            if let reason = host.fallback {
                fallback(OuroAppFallbackPage(reason: reason, carryOn: host.canCarryOn ? { [host] in host.carryOn() } : nil))
            } else if let tree = host.tree {
                screen(OuroAppScreen(tree: tree, focus: host.focus, refusals: host.refusals) { [weak host] in host?.send($0, drawn: tree) })
            } else {
                Color.clear
            }
        }
        .onChange(of: [textSize / 100, reducedMotion ? 1 : 0], initial: true) { _, now in
            host.update(textSize: now[0], reducedMotion: now[1] == 1)
        }
        .onAppear { host.appeared(inBack: scenePhase == .background) }
        .onOpenURL { host.open($0) }
    }
}

/// One screen to draw, and the way to answer it.
public struct OuroAppScreen {
    public let tree: ComposedNode
    public let focus: OuroAppFocus?
    /// See ``OuroAppHost/refusals``.
    public let refusals: [String: Int]
    /// Sends what a person did to a part of this screen.
    public let send: @MainActor (OuroAppEvent) -> Void
}

/// What the app's own page needs to know.
public struct OuroAppFallbackPage {
    public let reason: OuroAppFallback
    /// Offer this when it's there: it carries on here, and asks the other copy of the app to let go.
    public let carryOn: (@MainActor () -> Void)?
}
