public import SwiftUI
public import WebKit

/// The fold as Ouro HX for web's `useFoldPosture` reads it: its `OuroFoldHostInput`, field for field.
struct OuroFoldWebReport: Encodable, Equatable {
    struct Hinge: Encodable, Equatable {
        var kind: String
        var angleDegrees: Double?
    }

    struct Region: Encodable, Equatable {
        struct Frame: Encodable, Equatable { var x, y, width, height: Double }
        var frame: Frame
        var isActive: Bool
    }

    var hinge: Hinge
    var regions: [Region]

    /// `origin` is where the page's top left corner is in the web view, which is where the page counts from, and `zoom`
    /// is how many points one of the page's pixels takes.
    init(hinge: OuroHinge, regions: [OuroFoldRegion], origin: CGPoint = .zero, zoom: CGFloat = 1) {
        self.hinge = switch hinge {
        case .none: Hinge(kind: "none")
        case .closed: Hinge(kind: "closed")
        case .fullyOpen: Hinge(kind: "fullyOpen")
        case let .partiallyOpen(angle): Hinge(kind: "partiallyOpen", angleDegrees: angle)
        }
        self.regions = regions.map {
            Region(frame: .init(x: ($0.frame.minX - origin.x) / zoom, y: ($0.frame.minY - origin.y) / zoom,
                                width: $0.frame.width / zoom, height: $0.frame.height / zoom),
                   isActive: $0.isActive)
        }
    }

    /// Leaves the report on `window` for a page that isn't listening yet, then tells one that is. A page that already has
    /// this report hears nothing. `nil` when a number in it is infinite or not a number, which JSON cannot say.
    var script: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(self) else { return nil }
        return """
        (() => {
            const told = \(String(decoding: data, as: UTF8.self));
            if (JSON.stringify(window.ouroFoldInput) === JSON.stringify(told)) return;
            window.ouroFoldInput = told;
            window.dispatchEvent(new CustomEvent("ouro-fold-input", { detail: told }));
        })()
        """
    }
}

/// Holds each web view's latest fold, and sends it when it changes, to each page the web view shows, and when the page
/// moves or zooms in the web view.
@MainActor
final class OuroFoldWebReporter {
    static let shared = OuroFoldWebReporter()

    private final class Watched {
        var hinge: OuroHinge = .none
        var regions: [OuroFoldRegion] = []
        var origin: CGPoint?
        var observations: [NSKeyValueObservation] = []
    }

    private let watched = NSMapTable<WKWebView, Watched>.weakToStrongObjects()

    func report(hinge: OuroHinge, regions: [OuroFoldRegion], to webView: WKWebView) {
        let fold = watched.object(forKey: webView) ?? watch(webView)
        fold.hinge = hinge
        fold.regions = regions
        send(to: webView)
    }

    /// Loading is watched from outside the page because no script runs when WebKit brings a page back whole, as Back
    /// does, and an app may clear the web view's user scripts.
    private func watch(_ webView: WKWebView) -> Watched {
        let fold = Watched()
        fold.observations = [
            webView.observe(\.estimatedProgress) { webView, _ in
                MainActor.assumeIsolated { OuroFoldWebReporter.shared.send(to: webView) }
            },
            webView.observe(\.isLoading) { webView, _ in
                MainActor.assumeIsolated { OuroFoldWebReporter.shared.send(to: webView) }
            },
            webView.observe(\.pageZoom) { webView, _ in
                MainActor.assumeIsolated { OuroFoldWebReporter.shared.send(to: webView) }
            },
        ]
        #if os(iOS)
        // The inset settles after the page says its `viewport-fit`, and moves the page as it does.
        fold.observations.append(webView.scrollView.observe(\.contentOffset) { [weak webView] _, _ in
            MainActor.assumeIsolated {
                if let webView { OuroFoldWebReporter.shared.pageMoved(in: webView) }
            }
        })
        if #available(iOS 26.0, *) {
            fold.observations.append(webView.observe(\.obscuredContentInsets) { webView, _ in
                MainActor.assumeIsolated { OuroFoldWebReporter.shared.send(to: webView) }
            })
        }
        #endif
        watched.setObject(fold, forKey: webView)
        return fold
    }

    /// Scrolling moves the content, not the page's corner, so it sends nothing.
    private func pageMoved(in webView: WKWebView) {
        if watched.object(forKey: webView)?.origin != Self.origin(of: webView) { send(to: webView) }
    }

    /// WebKit starts the page below the safe area unless the page says `viewport-fit=cover`, or, once the app sets
    /// `obscuredContentInsets`, at those and nowhere else.
    private static func origin(of webView: WKWebView) -> CGPoint {
        #if os(iOS)
        var inset = webView.scrollView.adjustedContentInset
        if #available(iOS 26.0, *), webView.obscuredContentInsets != .zero { inset = webView.obscuredContentInsets }
        return CGPoint(x: inset.left, y: inset.top)
        #else
        return .zero
        #endif
    }

    private func send(to webView: WKWebView) {
        guard let fold = watched.object(forKey: webView) else { return }
        let origin = Self.origin(of: webView)
        fold.origin = origin
        let report = OuroFoldWebReport(hinge: fold.hinge, regions: fold.regions, origin: origin, zoom: webView.pageZoom)
        guard let script = report.script else { return }
        webView.evaluateJavaScript(script, in: nil, in: .page)
    }
}

private struct OuroFoldWebReporting: ViewModifier {
    let webView: WKWebView
    @State private var hinge: OuroHinge = .none

    private struct Reading: Equatable {
        var hinge: OuroHinge
        var regions: [OuroFoldRegion]
        var size: CGSize
        var safeArea: EdgeInsets
        var webView: ObjectIdentifier
    }

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    let regions = OuroFoldReader<EmptyView>.divisions(in: proxy, mirrored: false)
                    let reading = Reading(hinge: hinge, regions: regions, size: proxy.size, safeArea: proxy.safeAreaInsets,
                                          webView: ObjectIdentifier(webView))
                    Color.clear.onChange(of: reading, initial: true) { _, new in
                        OuroFoldWebReporter.shared.report(hinge: new.hinge, regions: new.regions, to: webView)
                    }
                }
            }
            .ouroHinge($hinge)
    }
}

extension View {
    /// Tells the page in `webView` about the fold and the hinge, for Ouro HX for web's `useFoldPosture` to work out its
    /// posture from. It is told again whenever either changes, and so is each page the web view opens or goes back to,
    /// for as long as the web view lives.
    ///
    /// The page needs `<meta name="viewport" content="width=device-width, initial-scale=1">`. At any other scale the fold
    /// is told in the wrong place. Pinch zoom isn't followed.
    ///
    /// To keep the page clear of a bar that floats over it, set the web view's `obscuredContentInsets` and give its
    /// scroll view the same insets. With only the first, turning the device can slide the whole page under the bar, and
    /// with only the second the page doesn't start there. Either way the fold is told in the wrong place.
    ///
    /// ```swift
    /// webView.scrollView.contentInsetAdjustmentBehavior = .never
    /// webView.scrollView.contentInset = insets
    /// webView.obscuredContentInsets = insets
    /// ```
    ///
    /// Put it on the view that shows the web view, before `.ignoresSafeArea()`, so both measure from the same corner:
    ///
    /// ```swift
    /// PageView(webView: webView)
    ///     .ouroReportsFold(to: webView)
    ///     .ignoresSafeArea()
    /// ```
    public func ouroReportsFold(to webView: WKWebView) -> some View { modifier(OuroFoldWebReporting(webView: webView)) }
}
