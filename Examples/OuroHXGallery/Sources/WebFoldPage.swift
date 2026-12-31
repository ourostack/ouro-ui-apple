import OuroHX
import SwiftUI
import WebKit

/// `-webFold cover`, `auto`, `zoomed`, `rtl`, `inset` or `hook`: a web page in place of the gallery's, told the fold by `ouroReportsFold(to:)`.
/// The page draws a line where it was told the fold is, for FoldPostureTests to find on the screen. With `cover` the
/// page runs under the safe area (`viewport-fit=cover`); with `auto` WebKit starts it below; `zoomed` is `cover` at one and a half times the size;
/// `rtl` is `cover` in a right-to-left app, with a gap on the right so the fold is off the web view's centre;
/// `inset` is `cover` with `obscuredContentInsets`, set once the page has its first report;
/// `hook` is the page Examples/WebFoldHook builds with Ouro HX for web's own fold hook.
struct WebFoldPage: View {
    static var fit: String? { UserDefaults.standard.string(forKey: "webFold") }
    @State private var webView = WKWebView()

    var body: some View {
        WebPageView(webView: webView)
            .ouroReportsFold(to: webView)
            .ignoresSafeArea()
            .padding(.leading, Self.fit == "rtl" ? 160 : 0)
            .environment(\.layoutDirection, Self.fit == "rtl" ? .rightToLeft : .leftToRight)
            .task {
                if Self.fit == "zoomed" { webView.pageZoom = 1.5 }
                if Self.fit == "hook" {
                    guard let page = Bundle.main.url(forResource: "web-fold-hook", withExtension: "html") else {
                        webView.loadHTMLString("<p>Not built. Fix: npm ci && npm run build in Examples/WebFoldHook, then xcodegen generate.</p>", baseURL: nil)
                        return
                    }
                    webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
                    return
                }
                webView.loadHTMLString(Self.html, baseURL: nil)
                #if os(iOS)
                if Self.fit == "inset", #available(iOS 26.0, *) {
                    while webView.isLoading { try? await Task.sleep(for: .milliseconds(50)) }
                    let insets = UIEdgeInsets(top: 100, left: 60, bottom: 0, right: 0)
                    // WebKit keeps the page inside the scroll view's insets when the device turns, so both have them.
                    webView.scrollView.contentInsetAdjustmentBehavior = .never
                    webView.scrollView.contentInset = insets
                    webView.obscuredContentInsets = insets
                }
                #endif
            }
    }

    private static var html: String {
        """
        <!doctype html>
        <html lang="en">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=\(fit == "auto" ? "auto" : "cover")">
        <title>Fold</title>
        <style>#fold { position: fixed; background: #c2410c; } #corner { position: fixed; left: 0; top: 0; width: 8px; height: 8px; background: #1d4ed8; }</style>
        <div id="fold" role="img"></div>
        <div id="corner" role="img" aria-label="Page's corner"></div>
        <script>
        function draw() {
            const told = window.ouroFoldInput;
            const fold = document.getElementById("fold");
            const frame = told?.regions[0]?.frame;
            fold.hidden = !frame;
            if (!frame) return;
            const width = Math.max(4, frame.width), height = Math.max(4, frame.height);
            fold.style.left = frame.x + frame.width / 2 - width / 2 + "px";
            fold.style.top = frame.y + frame.height / 2 - height / 2 + "px";
            fold.style.width = width + "px";
            fold.style.height = height + "px";
            fold.setAttribute("aria-label", "Page's fold, " + told.hinge.kind);
        }
        window.addEventListener("ouro-fold-input", draw);
        draw();
        </script>
        </html>
        """
    }
}

#if os(iOS)
private struct WebPageView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_: WKWebView, context: Context) {}
}
#else
private struct WebPageView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_: WKWebView, context: Context) {}
}
#endif
