import CoreGraphics
import Foundation
@testable import OuroHX
import Testing
import WebKit

@Suite @MainActor struct FoldWebReportTests {
    private let fold = OuroFoldRegion(frame: CGRect(x: 390, y: 0, width: 20, height: 600), isActive: false)

    @Test func theReportIsWhatTheWebHookReads() throws {
        let bent = OuroFoldWebReport(hinge: .partiallyOpen(angleDegrees: 100), regions: [fold])
        let script = try #require(bent.script)
        #expect(script.contains(#"{"hinge":{"angleDegrees":100,"kind":"partiallyOpen"},"regions":[{"frame":{"height":600,"width":20,"x":390,"y":0},"isActive":false}]}"#))
        #expect(OuroFoldWebReport(hinge: .none, regions: []).hinge == .init(kind: "none"))
        #expect(OuroFoldWebReport(hinge: .closed, regions: []).hinge == .init(kind: "closed"))
        #expect(OuroFoldWebReport(hinge: .fullyOpen, regions: []).hinge == .init(kind: "fullyOpen"))
    }

    @Test func aFoldIsMeasuredFromThePagesCorner() {
        let report = OuroFoldWebReport(hinge: .fullyOpen, regions: [fold], origin: CGPoint(x: 40, y: 60))
        #expect(report.regions.first?.frame == .init(x: 350, y: -60, width: 20, height: 600))
    }

    @Test func aFoldIsMeasuredInTheZoomedPagesPixels() {
        let report = OuroFoldWebReport(hinge: .fullyOpen, regions: [fold], origin: CGPoint(x: 40, y: 60), zoom: 2)
        #expect(report.regions.first?.frame == .init(x: 175, y: -30, width: 10, height: 300))
    }

    @Test func aNumberJSONCannotSayIsNotSent() {
        #expect(OuroFoldWebReport(hinge: .partiallyOpen(angleDegrees: .nan), regions: []).script == nil)
    }

    @Test(.timeLimit(.minutes(1))) func eachPageTheWebViewOpensIsToldTheLatestFold() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        #expect(try await kind(in: webView, page: "one") == "fullyOpen")
        // The next page is told too, and gets the latest.
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: webView)
        #expect(try await kind(in: webView, page: "two") == "closed")
    }

    @Test(.timeLimit(.minutes(1))) func webViewsThatShareAConfigurationEachHearTheirOwnFold() async throws {
        let configuration = WKWebViewConfiguration()
        let left = WKWebView(frame: .zero, configuration: configuration)
        let right = WKWebView(frame: .zero, configuration: configuration)
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: left)
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [], to: right)
        #expect(try await kind(in: left, page: "left") == "closed")
        #expect(try await kind(in: right, page: "right") == "fullyOpen")
    }

    @Test(.timeLimit(.minutes(1))) func aPageThePersonGoesBackToIsToldTheLatestFold() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "fold-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for page in ["one", "two"] {
            try Data(html(page).utf8).write(to: folder.appending(path: "\(page).html"))
        }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        webView.loadFileURL(folder.appending(path: "one.html"), allowingReadAccessTo: folder)
        try await waitUntil("window.ouroFoldInput?.hinge.kind === 'fullyOpen'", in: webView, page: "one")
        webView.loadFileURL(folder.appending(path: "two.html"), allowingReadAccessTo: folder)
        try await waitUntil("window.ouroFoldInput?.hinge.kind === 'fullyOpen'", in: webView, page: "two")
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: webView)
        webView.goBack()
        try await waitUntil("window.ouroFoldInput?.hinge.kind === 'closed'", in: webView, page: "one")
    }

    @Test(.timeLimit(.minutes(1))) func zoomingThePageMovesItsFold() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        webView.loadHTMLString(html("zoom"), baseURL: nil)
        try await waitUntil("window.ouroFoldInput?.regions[0].frame.x === 390", in: webView, page: "zoom")
        webView.pageZoom = 2
        try await waitUntil("window.ouroFoldInput?.regions[0].frame.x === 195", in: webView, page: "zoom")
    }

    @Test(.timeLimit(.minutes(1))) func aPageHearsEachFoldOnce() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        webView.loadHTMLString(html("once"), baseURL: nil)
        try await waitUntil("document.readyState === 'complete'", in: webView, page: "once")
        _ = try await webView.callAsyncJavaScript(
            "window.heard = []; addEventListener('ouro-fold-input', (event) => heard.push(event.detail === window.ouroFoldInput ? event.detail.hinge.kind : 'something else'))",
            in: nil, contentWorld: .page)
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: webView)
        try await waitUntil("heard.at(-1) === 'closed'", in: webView, page: "once")
        try await waitUntil("heard.join() === 'fullyOpen,closed'", in: webView, page: "once")
    }

    /// Opens a page and answers the hinge it was told, once it has been told.
    private func kind(in webView: WKWebView, page: String) async throws -> String? {
        webView.loadHTMLString(html(page), baseURL: nil)
        try await waitUntil("!!window.ouroFoldInput", in: webView, page: page)
        return try await webView.callAsyncJavaScript("return window.ouroFoldInput.hinge.kind", in: nil, contentWorld: .page) as? String
    }

    private func html(_ page: String) -> String { "<!doctype html><title>\(page)</title><p>\(page)</p>" }

    /// Waits until `page` is showing and `condition` holds in it; the test's time limit ends a wait that never does.
    private func waitUntil(_ condition: String, in webView: WKWebView, page: String) async throws {
        while true {
            let answer = try? await webView.callAsyncJavaScript("return document.title === page && (\(condition))",
                                                                arguments: ["page": page], in: nil, contentWorld: .page)
            if answer as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
