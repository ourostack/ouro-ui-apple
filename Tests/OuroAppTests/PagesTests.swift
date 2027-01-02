import OuroA2UI
import SwiftUI
import Testing
@testable import OuroApp

/// The system's share sheet and text page, with a system that does as it's told.
@Suite(.serialized) @MainActor struct PagesTests {
    private static let pace = OuroAppPages.Pace(look: .milliseconds(5), lastWord: .milliseconds(50), turn: .milliseconds(200))

    /// What a page says, and what the job then answers. Nil: it goes without a word.
    nonisolated static let endings: [(Result<String, OuroAppFailure>?, OuroAppAnswer)] = [
        (.success("sent"), .ok("sent")), (.success("closed"), .ok("closed")), (.success("unknown"), .ok("unknown")),
        (.failure(.refused), .failed(.refused)), (nil, .ok("unknown")),
    ]

    @Test(arguments: endings) func whenThePageHasGoneTheJobHasEndedAndTheNextOpens(said: Result<String, OuroAppFailure>?, answer: OuroAppAnswer) async throws {
        let system = FakeSystem(), host = TestHost(try TestPlace(), pages: OuroAppPages(system: system, pace: Self.pace))
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.share("one")
        try await until("the page") { system.pages.count == 1 }
        // The sheet can speak and stay. Until it has gone, another is refused.
        system.pages[0].said = said
        host.share("two")
        try await until("the refusal") { host.answers["two"] == .failed(.refused) }
        #expect(host.answers["one"] == nil)
        system.pages[0].isOpen = false
        try await until("the answer") { host.answers["one"] == answer }
        host.share("three")
        try await until("the next page") { system.pages.count == 2 }
        await host.close()
    }

    @Test func aCancelledPageClosesBeforeTheNextOpens() async throws {
        let system = FakeSystem(), host = TestHost(try TestPlace(), pages: OuroAppPages(system: system, pace: Self.pace))
        host.open()
        try await until("the first screen") { host.words == "none" }
        host.share("one")
        try await until("the page") { system.pages.count == 1 }
        host.share("two", cancelling: "one")
        try await until("both answers") { host.answers["two"] == .failed(.refused) && host.answers["one"] == .failed(.cancelled) }
        host.share("three")
        try await until("the next page") { system.pages.count == 2 }
        #expect(system.pages[0].isClosed)
        #expect(!system.openedTwo)
        // It's marked `finish`, and still closes with the app.
        await host.close()
        try await until("the page to close") { system.pages[1].isClosed }
    }

    @Test func aSheetThatCannotOpenIsRefused() async throws {
        let system = FakeSystem()
        system.isBusy = true
        await #expect(throws: OuroAppFailure.refused) { try await OuroAppPages(system: system, pace: Self.pace).run(.share(text: "Join me")) }
    }

    @Test func withoutTextsALinkOpensInstead() async throws {
        let system = FakeSystem(), pages = OuroAppPages(system: system, pace: Self.pace)
        system.hasTexts = false
        #expect(try await pages.run(.compose(text: "Join me", to: "+1 (555) 010-0100", subject: "Hi")) == "unknown")
        #expect(try await pages.run(.compose(text: "Join me", to: "pal@example.com", subject: "Hi")) == "unknown")
        #expect(try await pages.run(.compose(text: "Join me")) == "unknown")
        #expect(system.links == ["sms:+15550100100?body=Join%20me", "mailto:pal@example.com?subject=Hi&body=Join%20me", "sms:?body=Join%20me"])
        system.opensLinks = false
        for to in ["5550100", "pal@example.com"] {
            await #expect(throws: OuroAppFailure.unsupported) { try await pages.run(.compose(text: "Join me", to: to)) }
        }
        #expect(system.pages.isEmpty)
    }

    @Test(arguments: ["555&body=x?a#b\nc%26,d+e", "a&cc=b@x.test?bcc=c@x.test#d\r\ne%26,f+g@example.com"]) func nothingInALinkAddsAField(to: String) throws {
        let words = "1 & 2 = 3?\n#4 100% +5; é 👋&body=no&subject=no"
        let link = try #require(OuroAppPages.link(words, to: to, subject: words)), parts = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false))
        let isEmail = link.scheme == "mailto"
        #expect(parts.fragment == nil)
        #expect(parts.queryItems == (isEmail ? [URLQueryItem(name: "subject", value: words)] : []) + [URLQueryItem(name: "body", value: words)])
        // A comma would be another person, and some apps read a plus as a space.
        #expect(!link.absoluteString.contains(","))
        #expect(parts.percentEncodedQuery?.contains("+") == false)
        #expect(parts.path == (isEmail ? to : "555&body=x?a#bc%26,d+e"))
    }

    @Test func aPartSaysWhereItIsUntilItHasGone() async throws {
        let place = try TestPlace()
        let host = OuroAppHost(store: place.store, rules: OuroScreenCatalog()) { message in
            func button(_ id: String) -> ComposedNode { ComposedNode(id: id, component: "Screen.Button", props: ["label": .string("Invite")]) }
            return switch message.content {
            case .start: OuroAppReply(tree: button("invite"))
            case .event: OuroAppReply(tree: button("other"))
            default: OuroAppReply()
            }
        }
        let window = TestWindow(OuroApp(host) { OuroAppParts($0) } fallback: { _ in EmptyView() })
        try await until("the button") { host.tree?.id == "invite" }
        host.parts.press("invite")
        try await until("its place") { host.parts.pressedView.map { $0.bounds.width > 20 && $0.bounds.height > 20 } == true }
        host.send(OuroAppEvent(id: "invite", "press"), drawn: try #require(host.tree))
        try await until("the button to go") { host.tree?.id == "other" && host.parts.pressedView == nil }
        await host.close()
        window.close()
    }
}

@MainActor private final class FakePage: OuroAppPage {
    var said: Result<String, OuroAppFailure>?
    var isOpen = true
    var isClosed = false

    func close() {
        isClosed = true
        // As the real ones do, it takes a while to go.
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            isOpen = false
        }
    }
}

@MainActor private final class FakeSystem: OuroAppPageSystem {
    var pages: [FakePage] = []
    var links: [String] = []
    var hasTexts = true
    var opensLinks = true
    var isBusy = false
    var openedTwo = false

    private func page() -> FakePage? {
        guard !isBusy else { return nil }
        if pages.contains(where: \.isOpen) { openedTwo = true }
        let page = FakePage()
        pages.append(page)
        return page
    }

    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)? { page() }
    func canText(_ text: String) -> Bool { hasTexts }
    func compose(_ text: String, to: String?) -> (any OuroAppPage)? { page() }
    func open(_ link: URL) async -> Bool {
        links.append(link.absoluteString)
        return opensLinks
    }
}

/// The real system, and the pages it opened.
@MainActor private final class RealSystem: OuroAppPageSystem {
    let real: OuroAppSystem
    var pages: [any OuroAppPage] = []

    init(_ parts: OuroScreenPlaces) { real = OuroAppSystem(parts: parts) }

    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)? {
        let page = real.share(text: text, url: url, subject: subject)
        if let page { pages.append(page) }
        return page
    }
    func canText(_ text: String) -> Bool { real.canText(text) }
    func compose(_ text: String, to: String?) -> (any OuroAppPage)? { real.compose(text, to: to) }
    func open(_ link: URL) async -> Bool { false }
}

#if canImport(UIKit)
import MessageUI

/// The real share sheet, over the example app. On an iPad it has to point at something.
@Suite(.serialized) @MainActor struct SheetTests {
    private static let share = OuroAppJob.Work.share(text: "Join me", url: "https://example.com/i/ab", subject: "An invitation")

    @Test func theSheetPointsAtThePartAndCopyIsNeverSent() async throws {
        let parts = OuroScreenPlaces(), system = RealSystem(parts), pages = OuroAppPages(system: system)
        let window = TestWindow(Color.clear.frame(width: 80, height: 40).modifier(OuroScreenPlace(id: "invite")).environment(\.ouroScreenPlaces, parts))
        parts.press("invite")
        try await until("the part") { (parts.pressedView?.bounds.width ?? 0) > 0 }
        let part = try #require(parts.pressedView), place = part.convert(part.bounds, to: nil)
        let page = try await open(pages, system)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let popover = try #require(page.controller.popoverPresentationController)
            #expect(popover.sourceRect == place)
        }
        // What the system says for Copy. The person then closes the sheet, which takes nothing back.
        page.controller.completionWithItemsHandler?(.copyToPasteboard, true, nil, nil)
        page.controller.completionWithItemsHandler?(nil, false, nil, nil)
        #expect(try await end(page) == .ok("unknown"))
        window.close()
    }

    @Test func itOpensInTheMiddleWhenThePartHasGone() async throws {
        let parts = OuroScreenPlaces(), system = RealSystem(parts), pages = OuroAppPages(system: system)
        parts.press("gone")
        var page = try await open(pages, system)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let popover = try #require(page.controller.popoverPresentationController), bounds = try #require(page.below?.view.bounds)
            #expect(popover.sourceRect.origin == CGPoint(x: bounds.midX, y: bounds.midY))
        }
        page.controller.completionWithItemsHandler?(nil, false, nil, nil)
        #expect(try await end(page) == .ok("closed"))

        page = try await open(pages, system)
        page.controller.completionWithItemsHandler?(.mail, false, nil, CocoaError(.fileNoSuchFile))
        #expect(try await end(page) == .failed(.refused))

        page = try await open(pages, system)
        page.controller.completionWithItemsHandler = nil
        #expect(try await end(page) == .ok("unknown"))
    }

    @Test func eachResultOfTheTextPageHasItsAnswer() {
        #expect(OuroAppTextPage.answer(.sent) == .success("sent"))
        #expect(OuroAppTextPage.answer(.cancelled) == .success("closed"))
        #expect(OuroAppTextPage.answer(.failed) == .failure(.refused))
    }

    @MainActor private final class Ending { var answer: OuroAppAnswer? }
    private let ending = Ending()

    private func open(_ pages: OuroAppPages, _ system: RealSystem) async throws -> OuroAppSharePage {
        let before = system.pages.count
        ending.answer = nil
        Task {
            do { ending.answer = .ok(try await pages.run(Self.share)) } catch { ending.answer = .failed(error as? OuroAppFailure ?? .cancelled) }
        }
        try await until("the sheet") { system.pages.count > before || ending.answer != nil }
        let page = try #require(system.pages.last as? OuroAppSharePage)
        try await until("the sheet on the screen") { page.controller.viewIfLoaded?.window != nil && !page.controller.isBeingPresented }
        #expect(ending.answer == nil)
        return page
    }

    /// The person closes it.
    private func end(_ page: OuroAppSharePage) async throws -> OuroAppAnswer? {
        #expect(page.isOpen)
        page.controller.presentingViewController?.dismiss(animated: true)
        try await until("the answer") { ending.answer != nil }
        #expect(!page.isOpen)
        return ending.answer
    }
}
#else
@Suite(.serialized) @MainActor struct ShareMenuTests {
    private func page(_ window: NSWindow) -> OuroAppServicePage { OuroAppServicePage(over: window, subject: "Hi") }

    @Test func eachEndingOfTheShareMenuHasItsAnswer() throws {
        let window = NSWindow(), picker = NSSharingServicePicker(items: ["Join me"]), copy = NSSharingService(title: "Copy", image: NSImage(), alternateImage: nil) {}
        let closed = page(window)
        closed.sharingServicePicker(picker, didChoose: nil)
        #expect(closed.said == .success("closed"))

        let copied = page(window)
        copied.sharingServicePicker(picker, didChoose: copy)
        #expect(copied.said == nil)
        copied.sharingService(copy, willShareItems: [])
        #expect(copy.subject == "Hi")
        copied.sharingService(copy, didShareItems: [])
        #expect(copied.said == .success("unknown"))

        let failed = page(window)
        failed.sharingService(copy, didFailToShareItems: [], error: CocoaError(.fileNoSuchFile))
        #expect(failed.said == .failure(.refused))

        let cancelled = page(window)
        cancelled.sharingService(copy, didFailToShareItems: [], error: CocoaError(.userCancelled))
        #expect(cancelled.said == .success("closed"))
    }

    /// Only in CI, because it opens the real menu on the screen.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] != nil)) func theMenuOpensAndClosesAndTheNextOpens() async throws {
        let parts = OuroScreenPlaces(), system = RealSystem(parts), pages = OuroAppPages(system: system)
        let window = TestWindow(Color.clear.frame(width: 80, height: 40).modifier(OuroScreenPlace(id: "invite")).environment(\.ouroScreenPlaces, parts))
        try await until("the part") { parts.press("invite"); return (parts.pressedView?.bounds.width ?? 0) > 0 }
        for count in 1...2 {
            let job = Task { try await pages.run(.share(text: "Join me", url: "https://example.com/i/ab")) }
            try await until("the menu") { system.pages.count == count }
            job.cancel()
            _ = await job.result
        }
        window.close()
    }
}
#endif
