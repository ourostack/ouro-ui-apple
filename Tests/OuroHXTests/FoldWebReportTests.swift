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

    @Test func eachPageTheWebViewOpensIsToldTheLatestFold() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        #expect(try await kind(in: webView, page: "one") == "fullyOpen")
        // The next page is told too, and gets the latest.
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: webView)
        #expect(try await kind(in: webView, page: "two") == "closed")
    }

    @Test func webViewsThatShareAConfigurationEachHearTheirOwnFold() async throws {
        let configuration = WKWebViewConfiguration()
        let left = WKWebView(frame: .zero, configuration: configuration)
        let right = WKWebView(frame: .zero, configuration: configuration)
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: left)
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [], to: right)
        #expect(try await kind(in: left, page: "left") == "closed")
        #expect(try await kind(in: right, page: "right") == "fullyOpen")
    }

    @Test func aPageThePersonGoesBackToIsToldTheLatestFold() async throws {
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

    @Test func zoomingThePageMovesItsFold() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        webView.loadHTMLString(html("zoom"), baseURL: nil)
        try await waitUntil("window.ouroFoldInput?.regions[0].frame.x === 390", in: webView, page: "zoom")
        webView.pageZoom = 2
        try await waitUntil("window.ouroFoldInput?.regions[0].frame.x === 195", in: webView, page: "zoom")
    }

    @Test func aPageHearsEachFoldOnce() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        webView.loadHTMLString(html("once"), baseURL: nil)
        try await waitUntil("document.readyState === 'complete'", in: webView, page: "once")
        try await waitUntil(
            "(window.heard = [], addEventListener('ouro-fold-input', (event) => heard.push(event.detail === window.ouroFoldInput ? event.detail.hinge.kind : 'something else')), true)",
            in: webView, page: "once")
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        OuroFoldWebReporter.shared.report(hinge: .closed, regions: [], to: webView)
        try await waitUntil("heard.at(-1) === 'closed'", in: webView, page: "once")
        try await waitUntil("heard.join() === 'fullyOpen,closed'", in: webView, page: "once")
    }

    @Test func aPageThatIsNotToldFailsTheWait() async throws {
        let webView = try await loaded("untold")
        let failure = await #expect(throws: NeverHeld.self) {
            try await waitUntil("!!window.ouroFoldInput", in: webView, page: "untold", turns: 100)
        }
        #expect((failure?.saidNo ?? 0) > 0, "the page itself says it has no fold: \(String(describing: failure))")
    }

    @Test func aPageThatNeverAnswersFailsTheWait() async throws {
        let webView = try await loaded("silent")
        let failure = await #expect(throws: NeverHeld.self) {
            try await waitUntil("await (window.never = new Promise(() => {}))", in: webView, page: "silent", turns: 10)
        }
        #expect(failure?.saidNo == 0 && failure?.failed == 0, "\(String(describing: failure))")
    }

    /// The wait's turns can be over in 2 seconds, and other work holds the main actor for 3 as the page loads.
    @Test func aHeldMainActorDoesNotUseUpTheWait() async throws {
        let webView = try await loaded("before")
        OuroFoldWebReporter.shared.report(hinge: .fullyOpen, regions: [fold], to: webView)
        webView.loadHTMLString(html("held"), baseURL: nil)
        let hold = Task { _ = usleep(3_000_000) }
        try await waitUntil("window.ouroFoldInput?.hinge.kind === 'fullyOpen'", in: webView, page: "held", turns: 100)
        await hold.value
    }

    private func loaded(_ page: String) async throws -> WKWebView {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        webView.loadHTMLString(html(page), baseURL: nil)
        try await waitUntil("document.readyState === 'complete'", in: webView, page: page)
        return webView
    }

    /// Opens a page and answers the hinge it was told, once it has been told.
    private func kind(in webView: WKWebView, page: String) async throws -> String? {
        webView.loadHTMLString(html(page), baseURL: nil)
        return try await waitUntil("window.ouroFoldInput?.hinge.kind", in: webView, page: page)
    }

    private func html(_ page: String) -> String { "<!doctype html><title>\(page)</title><p>\(page)</p>" }

    /// Waits until `page` is showing and `condition` holds in it, and answers what it came to when that is words. Every
    /// call to a page goes through here. The wait is counted in turns on the main actor, not by the clock:
    /// `ComponentSnapshotTests` draws on the main actor for most of a minute, and WebKit can't load the page here until
    /// that lets go (#768). A held main actor costs one turn however long it takes. A page that never answers uses up the
    /// turns too, so every wait ends. A turn is at least 20 ms, and took about 140 on a GitHub Mac.
    @discardableResult
    private func waitUntil(_ condition: String, in webView: WKWebView, page: String, turns: Int = 3000) async throws -> String? {
        var look: Look?, failure = NeverHeld(page: page, condition: condition, turns: turns)
        for _ in 0..<turns {
            if look == nil {
                let asked = Look()
                look = asked
                webView.callAsyncJavaScript("return document.title === page ? ((\(condition)) || false) : null",
                                            arguments: ["page": page], in: nil, in: .page) { result in
                    asked.answer = switch result {
                    case let .success(value as Bool): value ? .yes(nil) : .no
                    case let .success(value as String): .yes(value)
                    case .success: .anotherPage
                    case .failure: .failed
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(20))
            guard let answer = look?.answer else { continue }
            switch answer {
            case let .yes(words): return words
            case .no: failure.saidNo += 1
            case .anotherPage: failure.anotherPage += 1
            case .failed: failure.failed += 1
            }
            look = nil
        }
        throw failure
    }

    @MainActor private final class Look {
        /// `failed` is WebKit's own answer, such as while the page is being replaced, or an error in the page.
        enum Answer { case yes(String?), no, anotherPage, failed }
        var answer: Answer?
    }

    private struct NeverHeld: Error, CustomStringConvertible {
        let page: String, condition: String, turns: Int
        var saidNo = 0, anotherPage = 0, failed = 0
        var description: String {
            "Page \(page) never met \(condition) in \(turns) turns. It said no \(saidNo) times, another page was showing \(anotherPage) times, and \(failed) looks failed."
        }
    }
}
