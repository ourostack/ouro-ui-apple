// Testable, because the example app builds these tests outside the package, where `package` names can't be seen otherwise.
@testable import OuroA2UI
import SwiftUI
import Testing
@testable import OuroApp

/// The system's share sheet and text page, with a system that does as it's told.
@Suite(.serialized) @MainActor struct PagesTests {
    /// The turn is long, because other tests can hold up the main thread while a page closes.
    private static let pace = OuroAppPages.Pace(look: .milliseconds(5), lastWord: .milliseconds(50), turn: .seconds(30))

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

    @Test func aPageThatNeverCameIsOpenedAgain() async throws {
        let system = FakeSystem(), pages = OuroAppPages(system: system, pace: Self.pace)
        let job = Task { try await pages.run(.share(text: "Join me")) }
        try await until("the page") { system.pages.count == 1 }
        system.pages[0].said = .failure(.refused)
        system.pages[0].neverCame = true
        system.pages[0].isOpen = false
        try await until("the next page") { system.pages.count == 2 }
        system.pages[1].said = .success("closed")
        system.pages[1].isOpen = false
        #expect(try await job.value == "closed")
    }

    /// Either job can be the first to see that the page has gone.
    @Test func aPageOpenedAgainWaitsForTheOneThatCameBetween() async throws {
        for _ in 1...10 {
            let system = FakeSystem(), pages = OuroAppPages(system: system, pace: Self.pace)
            let one = Task { try await pages.run(.share(text: "one")) }
            try await until("the page") { system.pages.count == 1 }
            let two = Task { try await pages.run(.share(text: "two")) }
            try await Task.sleep(for: .milliseconds(10))
            system.pages[0].said = .failure(.refused)
            system.pages[0].neverCame = true
            system.pages[0].isOpen = false
            for count in 2...3 {
                try await until("the next page") { system.pages.count >= count }
                try await Task.sleep(for: .milliseconds(30))
                #expect(system.pages.count == count)
                system.pages[count - 1].said = .success("closed")
                system.pages[count - 1].isOpen = false
            }
            #expect(try await one.value == "closed")
            #expect(try await two.value == "closed")
            #expect(!system.openedTwo)
        }
    }

    @Test func aSheetThatCannotOpenIsRefused() async throws {
        let system = FakeSystem()
        system.isBusy = true
        var pace = Self.pace
        pace.turn = .milliseconds(200)
        let pages = OuroAppPages(system: system, pace: pace)
        await #expect(throws: OuroAppFailure.refused) { try await pages.run(.share(text: "Join me")) }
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

    /// An escape stays as it was, also beside a letter that has to be encoded.
    @Test(arguments: [
        ("https://a.test/x%20y/é?q=é&z=a%26b%2B|c", "https://a.test/x%20y/%C3%A9?q=%C3%A9&z=a%26b%2B%7Cc"),
        ("https://a.test/50%/%zz#a%2Fb#c", "https://a.test/50%25/%25zz#a%2Fb%23c"),
        ("https://a.test:8080?list[]=(1,2)", "https://a.test:8080?list%5B%5D=(1,2)"),
        ("https://a.test", "https://a.test"),
    ]) func aSharedLinkIsTheOneThatWasGiven(link: String, shared: String) async throws {
        let system = FakeSystem()
        let job = Task { try await OuroAppPages(system: system, pace: Self.pace).run(.share(url: link)) }
        try await until("the page") { system.pages.count == 1 }
        #expect(system.shared.map(\.absoluteString) == [shared])
        job.cancel()
        _ = await job.result
    }

    /// The system ignores a page that's told to close while it's still coming.
    @Test func aPageThatDidNotCloseIsToldAgain() async throws {
        let system = FakeSystem()
        system.deafTimes = 3
        let pages = OuroAppPages(system: system, pace: Self.pace), job = Task { try await pages.run(.share(text: "Join me")) }
        try await until("the page") { system.pages.count == 1 }
        job.cancel()
        await #expect(throws: CancellationError.self) { try await job.value }
        try await until("the page to go") { !system.pages[0].isOpen }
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
    var neverCame = false
    var isClosed = false
    var deafTimes = 0

    func close() {
        deafTimes -= 1
        guard deafTimes < 0, !isClosed else { return }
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
    var shared: [URL] = []
    var deafTimes = 0
    var hasTexts = true
    var opensLinks = true
    var isBusy = false
    var openedTwo = false

    private func page() -> FakePage? {
        guard !isBusy else { return nil }
        if pages.contains(where: \.isOpen) { openedTwo = true }
        let page = FakePage()
        page.deafTimes = deafTimes
        pages.append(page)
        return page
    }

    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)? {
        if let url { shared.append(url) }
        return page()
    }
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
        let failed = try await end(page)
        #expect(failed == .failed(.refused))

        page = try await open(pages, system)
        page.controller.completionWithItemsHandler = nil
        #expect(try await end(page) == .ok("unknown"))
    }

    @Test func aWindowThatClosesEndsTheJobAndTheNextOpens() async throws {
        let parts = OuroScreenPlaces(), system = RealSystem(parts), pages = OuroAppPages(system: system)
        let window = TestWindow(Color.clear.frame(width: 80, height: 40).modifier(OuroScreenPlace(id: "invite")).environment(\.ouroScreenPlaces, parts))
        parts.press("invite")
        try await until("the part") { (parts.pressedView?.bounds.width ?? 0) > 0 }
        var page = try await open(pages, system)
        page.window?.windowScene = nil
        try await until("the answer") { ending.answer == .ok("unknown") }
        window.close()
        parts.press("gone")
        page = try await open(pages, system)
        #expect(try await end(page) != nil)
    }

    @Test func aCancelledSheetClosesThoughItWasStillComing() async throws {
        let system = RealSystem(OuroScreenPlaces()), pages = OuroAppPages(system: system)
        let job = Task { try await pages.run(Self.share) }
        try await until("the sheet") { system.pages.count == 1 }
        job.cancel()
        await #expect(throws: CancellationError.self) { try await job.value }
        try await until("the sheet to go") { !system.pages[0].isOpen }
        #expect(try await end(try await open(pages, system)) != nil)
    }

    /// The app can show a sheet of its own as soon as the cancelled one has gone.
    @Test func aCancelledSheetLeavesTheAppsNextSheetAlone() async throws {
        let system = RealSystem(OuroScreenPlaces()), pages = OuroAppPages(system: system), page = try await open(pages, system, cancelled: true)
        let below = try #require(page.below), own = UIViewController()
        while page.controller.presentingViewController != nil { try await Task.sleep(for: .milliseconds(1)) }
        below.present(own, animated: false)
        // Longer than a cancelled page is told to close.
        try await Task.sleep(for: .seconds(4))
        #expect(own.presentingViewController != nil)
        #expect(!page.isOpen)
        below.dismiss(animated: false)
        try await until("the app's sheet to go") { below.presentedViewController == nil }
    }

    /// The system holds the sheet back while it gets it ready. That's no reason to open another, or to say it was refused.
    @Test func oneSheetOpensHoweverLongItTakesToCome() async throws {
        let system = RealSystem(OuroScreenPlaces()), page = try await open(OuroAppPages(system: system), system)
        #expect(system.pages.count == 1)
        #expect(!(page.below is UIActivityViewController))
        #expect(page.controller.presentedViewController == nil)
        #expect(try await end(page) != nil)
    }

    /// As when a press shares and closes the app's own sheet it was in.
    @Test func aSheetEndsWhenWhatItWasToOpenOverGoesFirst() async throws {
        let (page, below) = try await sheetOverTheAppsOwn()
        try await closeBoth(page, below)
    }

    /// As when the app closes its own sheet by itself, while the person is looking at what they share from it.
    @Test func aSheetEndsWhenWhatItIsOverIsClosed() async throws {
        let (page, below) = try await sheetOverTheAppsOwn()
        try await until("the sheet on the screen") { page.controller.viewIfLoaded?.window != nil && !page.controller.isBeingPresented }
        #expect(page.isOpen)
        try await closeBoth(page, below)
    }

    /// The system only logs that it won't open a second page over the same one.
    @Test func aSheetTheSystemNeverOpensIsRefused() async throws {
        let system = RealSystem(OuroScreenPlaces()), page = try await open(OuroAppPages(system: system), system), below = try #require(page.below)
        let never = OuroAppSharePage(text: "Join me", url: nil, subject: nil, over: below, parts: OuroScreenPlaces())
        #expect(never.opens())
        never.comesBy = .now
        #expect(!never.isOpen)
        #expect(never.said == .failure(.refused))
        #expect(page.isOpen)
        #expect(try await end(page) != nil)
    }

    /// The text page can say how it ended before it has finished opening.
    @Test func aPageThatIsDoneWhileItIsStillComingCloses() async throws {
        let system = RealSystem(OuroScreenPlaces())
        let page = try #require(system.share(text: "Join me", url: nil, subject: nil) as? OuroAppSharePage)
        #expect(page.controller.presentingViewController == nil || page.controller.isBeingPresented)
        page.closeOnceItCan()
        try await until("the sheet to go") { !page.isOpen && page.controller.presentingViewController == nil }
    }

    @Test func eachResultOfTheTextPageHasItsAnswer() {
        #expect(OuroAppTextPage.answer(.sent) == .success("sent"))
        #expect(OuroAppTextPage.answer(.cancelled) == .success("closed"))
        #expect(OuroAppTextPage.answer(.failed) == .failure(.refused))
    }

    @MainActor private final class Ending { var answer: OuroAppAnswer? }
    private let ending = Ending()

    private func open(_ pages: OuroAppPages, _ system: RealSystem, cancelled: Bool = false) async throws -> OuroAppSharePage {
        let before = system.pages.count
        ending.answer = nil
        let job = Task {
            do { ending.answer = .ok(try await pages.run(Self.share)) } catch { ending.answer = .failed(error as? OuroAppFailure ?? .cancelled) }
        }
        try await until("the sheet") { system.pages.count > before || ending.answer != nil }
        let page = try #require(system.pages.last as? OuroAppSharePage)
        try await until("the sheet on the screen") { page.controller.viewIfLoaded?.window != nil && !page.controller.isBeingPresented }
        #expect(ending.answer == nil)
        if cancelled { job.cancel() }
        return page
    }

    /// A share over a sheet of the app's own, and what that one is over.
    private func sheetOverTheAppsOwn() async throws -> (OuroAppSharePage, UIViewController) {
        let system = RealSystem(OuroScreenPlaces()), first = try await open(OuroAppPages(system: system), system)
        let below = try #require(first.below), own = UIViewController()
        #expect(try await end(first) != nil)
        below.present(own, animated: false)
        try await until("the app's sheet") { own.viewIfLoaded?.window != nil && !own.isBeingPresented }
        let page = try #require(system.share(text: "Join me", url: nil, subject: nil) as? OuroAppSharePage)
        #expect(page.below === own)
        page.comesBy = .now + .seconds(600)
        return (page, below)
    }

    private func closeBoth(_ page: OuroAppSharePage, _ below: UIViewController) async throws {
        do {
            try await until("both sheets to go") {
                // The system ignores this while a sheet is on its way in or out.
                if let own = below.presentedViewController {
                    let top = own.presentedViewController ?? own
                    if !top.isBeingPresented, !top.isBeingDismissed { below.dismiss(animated: false) }
                }
                return !page.isOpen && below.presentedViewController == nil
            }
        } catch {
            let sheet = page.controller, own = page.below
            Issue.record("""
                open \(page.isOpen), presenting \(String(describing: sheet.presentingViewController)), in a window \(sheet.viewIfLoaded?.window != nil), \
                coming \(sheet.isBeingPresented), going \(sheet.isBeingDismissed); the app's sheet: still up \(below.presentedViewController != nil), \
                in a window \(own?.viewIfLoaded?.window != nil), under \(String(describing: own?.presentedViewController)), \
                coming \(own?.isBeingPresented == true), going \(own?.isBeingDismissed == true)
                """)
            throw error
        }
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
            await #expect(throws: CancellationError.self) { try await job.value }
            // Only a menu that was open tells its delegate that it closed.
            try await until("the menu to close") { system.pages[count - 1].said == .success("closed") }
        }
        window.close()
    }
}
#endif
