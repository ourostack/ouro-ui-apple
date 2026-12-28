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

    /// `origin` is where the page's top left corner is in the web view, which is where the page counts from.
    init(hinge: OuroHinge, regions: [OuroFoldRegion], origin: CGPoint = .zero) {
        self.hinge = switch hinge {
        case .none: Hinge(kind: "none")
        case .closed: Hinge(kind: "closed")
        case .fullyOpen: Hinge(kind: "fullyOpen")
        case let .partiallyOpen(angle): Hinge(kind: "partiallyOpen", angleDegrees: angle)
        }
        self.regions = regions.map {
            Region(frame: .init(x: $0.frame.minX - origin.x, y: $0.frame.minY - origin.y, width: $0.frame.width, height: $0.frame.height),
                   isActive: $0.isActive)
        }
    }

    /// Leaves the report on `window` for a page that isn't listening yet, then tells one that is. `nil` when a number
    /// in it is infinite or not a number, which JSON cannot say.
    var script: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(self) else { return nil }
        return "window.ouroFoldInput = \(String(decoding: data, as: UTF8.self)); "
            + "window.dispatchEvent(new CustomEvent(\"ouro-fold-input\", { detail: window.ouroFoldInput }));"
    }
}

/// Holds each web view's latest fold, and sends it when it changes and again to each page the web view opens.
@MainActor
final class OuroFoldWebReporter: NSObject, WKScriptMessageHandler {
    static let shared = OuroFoldWebReporter()

    private struct Fold {
        var hinge: OuroHinge
        var regions: [OuroFoldRegion]
    }

    private final class Box {
        var fold: Fold
        init(_ fold: Fold) { self.fold = fold }
    }

    private static let pageStarted = "ouroFoldPageStarted"
    /// Apart from the page's own scripts, so a page can't see or call the message handler.
    private static let world = WKContentWorld.world(name: "OuroFold")

    private let folds = NSMapTable<WKWebView, Box>.weakToStrongObjects()
    private let prepared = NSHashTable<WKUserContentController>.weakObjects()

    func report(hinge: OuroHinge, regions: [OuroFoldRegion], to webView: WKWebView) {
        prepare(webView.configuration.userContentController)
        folds.setObject(Box(Fold(hinge: hinge, regions: regions)), forKey: webView)
        send(to: webView)
    }

    func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
        if let webView = message.webView { send(to: webView) }
    }

    /// Once for each controller, which web views may share: adding a handler's name twice raises an exception.
    private func prepare(_ controller: WKUserContentController) {
        guard !prepared.contains(controller) else { return }
        prepared.add(controller)
        controller.add(self, contentWorld: Self.world, name: Self.pageStarted)
        controller.addUserScript(WKUserScript(source: "window.webkit.messageHandlers.\(Self.pageStarted).postMessage(null)",
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world))
    }

    private func send(to webView: WKWebView) {
        guard let fold = folds.object(forKey: webView)?.fold else { return }
        // WebKit starts the page below the safe area unless the page says `viewport-fit=cover`.
        #if os(iOS)
        let inset = webView.scrollView.adjustedContentInset
        let origin = CGPoint(x: inset.left, y: inset.top)
        #else
        let origin = CGPoint.zero
        #endif
        guard let script = OuroFoldWebReport(hinge: fold.hinge, regions: fold.regions, origin: origin).script else { return }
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
        var webView: ObjectIdentifier
    }

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    let regions = OuroFoldReader<EmptyView>.divisions(in: proxy)
                    let reading = Reading(hinge: hinge, regions: regions, size: proxy.size, webView: ObjectIdentifier(webView))
                    Color.clear.onChange(of: reading, initial: true) { _, new in
                        OuroFoldWebReporter.shared.report(hinge: new.hinge, regions: new.regions, to: webView)
                    }
                }
            }
            .ouroHinge($hinge)
    }
}

extension View {
    /// Tells the page in `webView` about the fold and the hinge, so Ouro HX for web's `useFoldPosture` answers there as
    /// ``OuroFoldReader`` does here. It is told again whenever either changes, and each page the web view opens is told
    /// as it starts.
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
