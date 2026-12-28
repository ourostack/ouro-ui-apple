import CoreGraphics
import Foundation
@testable import OuroHX
import Testing
import WebKit

@Suite @MainActor struct FoldWebReportTests {
    private let fold = OuroFoldRegion(frame: CGRect(x: 390, y: 0, width: 20, height: 600), isActive: false)

    @Test func theReportIsWhatTheWebHookReads() {
        let bent = OuroFoldWebReport(hinge: .partiallyOpen(angleDegrees: 100), regions: [fold])
        #expect(bent.script == #"window.ouroFoldInput = {"hinge":{"angleDegrees":100,"kind":"partiallyOpen"},"regions":[{"frame":{"height":600,"width":20,"x":390,"y":0},"isActive":false}]}; window.dispatchEvent(new CustomEvent("ouro-fold-input", { detail: window.ouroFoldInput }));"#)
        #expect(OuroFoldWebReport(hinge: .none, regions: []).hinge == .init(kind: "none"))
        #expect(OuroFoldWebReport(hinge: .closed, regions: []).hinge == .init(kind: "closed"))
        #expect(OuroFoldWebReport(hinge: .fullyOpen, regions: []).hinge == .init(kind: "fullyOpen"))
    }

    @Test func aFoldIsMeasuredFromThePagesCorner() {
        let report = OuroFoldWebReport(hinge: .fullyOpen, regions: [fold], origin: CGPoint(x: 40, y: 60))
        #expect(report.regions.first?.frame == .init(x: 350, y: -60, width: 20, height: 600))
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

    /// Opens a page and answers the hinge it was told, once it has been told.
    private func kind(in webView: WKWebView, page: String) async throws -> String? {
        webView.loadHTMLString("<!doctype html><title>\(page)</title><p>\(page)</p>", baseURL: nil)
        while true {
            let answer = try? await webView.callAsyncJavaScript(
                "return document.title === page && window.ouroFoldInput ? window.ouroFoldInput.hinge.kind : null",
                arguments: ["page": page], in: nil, contentWorld: .page)
            if let kind = answer as? String { return kind }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
