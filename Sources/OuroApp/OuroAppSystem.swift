import OuroA2UI
import SwiftUI
#if canImport(UIKit)
import MessageUI
import UIKit

/// The pages an iPhone and an iPad have.
@MainActor final class OuroAppSystem: OuroAppPageSystem {
    private let parts: OuroScreenPlaces

    nonisolated init(parts: OuroScreenPlaces) { self.parts = parts }

    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)? {
        guard let front else { return nil }
        let page = OuroAppSharePage(text: text, url: url, subject: subject, over: front, parts: parts)
        return page.opens() ? page : nil
    }

    func canText(_ text: String) -> Bool { MFMessageComposeViewController.canSendText() }

    func compose(_ text: String, to: String?) -> (any OuroAppPage)? {
        guard let front else { return nil }
        let page = OuroAppTextPage(text, to: to, over: front)
        return page.opens() ? page : nil
    }

    func open(_ link: URL) async -> Bool { await UIApplication.shared.open(link) }

    /// What is on top where the person pressed. Nil while that's coming or going, because nothing opens over it then.
    private var front: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = (parts.pressedView?.window ?? scene?.keyWindow ?? scene?.windows.first { !$0.isHidden })?.rootViewController else { return nil }
        while let next = top.presentedViewController { top = next }
        return top.isBeingPresented || top.isBeingDismissed ? nil : top
    }
}

/// A view controller of the system's over the app.
@MainActor class OuroAppControllerPage<Controller: UIViewController>: NSObject, OuroAppPage {
    let controller: Controller
    private(set) weak var below: UIViewController?
    private(set) weak var window: UIWindow?
    fileprivate(set) var said: Result<String, OuroAppFailure>?
    /// The system can hold a page back while it gets it ready, as it does the share sheet, and shows nothing of it till then. It only logs
    /// when it won't open one, so a page that hasn't come by this time never will.
    var comesBy = ContinuousClock.now + .seconds(10)
    private var hasCome = false
    private var hasGone = false
    private var isClosing = false

    init(_ controller: Controller, over below: UIViewController) {
        self.controller = controller
        self.below = below
        window = below.viewIfLoaded?.window
    }

    /// False when there's no window to open it in.
    func opens() -> Bool {
        below?.present(controller, animated: true) {
            self.hasCome = true
            // Nobody waits for it any more.
            guard self.isClosing || self.hasGone, !self.controller.isBeingDismissed else { return }
            self.controller.presentingViewController?.dismiss(animated: true) { self.hasGone = true }
        }
        return isOpen
    }

    /// Once it has gone it stays gone, whatever the app shows next. A window that's closed takes its pages with it, though they never hear.
    var isOpen: Bool {
        guard !hasGone else { return false }
        if controller.presentingViewController != nil { hasCome = true }
        // What it was to open over can go meanwhile, as when a press shares and closes the sheet it was in.
        let wasLeft = below?.viewIfLoaded?.window == nil
        let isWindowClosed = window?.windowScene.map { $0.activationState == .unattached } ?? true
        if hasCome {
            hasGone = presenter == nil || isWindowClosed || wentWithBelow
        } else if isWindowClosed || wasLeft || ContinuousClock.now >= comesBy {
            hasGone = true
            said = .failure(.refused)
        }
        return !hasGone
    }

    var neverCame: Bool { hasGone && !hasCome }

    /// The app closed what it was over, and that took it along. The two can still name each other then, so neither says that it has gone.
    private var wentWithBelow: Bool {
        guard controller.viewIfLoaded?.window == nil else { return false }
        var shown = window?.rootViewController
        while let next = shown, next !== below { shown = next.presentedViewController }
        return shown == nil
    }

    /// The share sheet can go first and leave up the page of what was picked, which says what came of it when it goes.
    private var presenter: UIViewController? {
        controller.presentingViewController ?? (said == nil && below?.presentedViewController != nil ? below : nil)
    }

    func close() {
        guard isOpen else { return }
        isClosing = true
        guard hasCome, let presenter, let top = presenter.presentedViewController, !top.isBeingPresented, !top.isBeingDismissed else { return }
        // What's over the app after that is the app's own, and stays.
        presenter.dismiss(animated: true) { self.hasGone = true }
    }

    /// Asks until it has gone.
    func closeOnceItCan() {
        Task {
            while isOpen {
                close()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}

final class OuroAppSharePage: OuroAppControllerPage<UIActivityViewController>, UIPopoverPresentationControllerDelegate {
    private let parts: OuroScreenPlaces

    init(text: String?, url: URL?, subject: String?, over below: UIViewController, parts: OuroScreenPlaces) {
        self.parts = parts
        let items = OuroAppPages.items(text, url)
        super.init(UIActivityViewController(activityItems: items.map { subject == nil ? $0 : OuroAppShared(item: $0, subject: subject) },
                                            applicationActivities: nil), over: below)
        controller.completionWithItemsHandler = { [weak self] _, completed, _, error in self?.heard(completed: completed, error) }
        // On an iPad it's a popover, and one that points at nothing stops the app.
        if let popover = controller.popoverPresentationController {
            popover.delegate = self
            popover.sourceView = below.view
            popover.sourceRect = place ?? middle
            if place == nil { popover.permittedArrowDirections = [] }
        }
    }

    /// `completed` is true for Copy and Save to Files too, so it never means sent. The sheet can speak more than once: closing it after
    /// something was done with the words, or failed, doesn't undo that.
    func heard(completed: Bool, _ error: (any Error)?) {
        if completed {
            said = .success("unknown")
        } else if case .success("unknown") = said {
            return
        } else if error != nil {
            said = .failure(.refused)
        } else if said == nil {
            said = .success("closed")
        }
    }

    /// The part last pressed, where it is now.
    private var place: CGRect? {
        guard let view = below?.view, let part = parts.pressedView, part.isDescendant(of: view) else { return nil }
        let place = part.convert(part.bounds, to: view)
        return place.isEmpty || !place.intersects(view.bounds) ? nil : place
    }

    private var middle: CGRect {
        guard let bounds = below?.view.bounds else { return .zero }
        return CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
    }

    func popoverPresentationController(_ popover: UIPopoverPresentationController, willRepositionPopoverTo rect: UnsafeMutablePointer<CGRect>,
                                       in view: AutoreleasingUnsafeMutablePointer<UIView>) {
        rect.pointee = place ?? middle
    }
}

/// What's shared, with a subject for an email.
private final class OuroAppShared: NSObject, UIActivityItemSource {
    private let item: Any
    private let subject: String?

    init(item: Any, subject: String?) {
        self.item = item
        self.subject = subject
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { item }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { item }
    func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { subject ?? "" }
}

final class OuroAppTextPage: OuroAppControllerPage<MFMessageComposeViewController>, @preconcurrency MFMessageComposeViewControllerDelegate {
    init(_ text: String, to: String?, over below: UIViewController) {
        super.init(MFMessageComposeViewController(), over: below)
        controller.body = text
        controller.recipients = to.map { [$0] }
        controller.messageComposeDelegate = self
    }

    static func answer(_ result: MessageComposeResult) -> Result<String, OuroAppFailure> {
        switch result {
        case .sent: .success("sent")
        case .cancelled: .success("closed")
        case .failed: .failure(.refused)
        @unknown default: .success("unknown")
        }
    }

    func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
        said = Self.answer(result)
        closeOnceItCan()
    }
}
#elseif canImport(AppKit)
import AppKit

/// The pages a Mac has.
@MainActor final class OuroAppSystem: OuroAppPageSystem {
    private let parts: OuroScreenPlaces

    nonisolated init(parts: OuroScreenPlaces) { self.parts = parts }

    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)? {
        guard let window, let view = window.contentView else { return nil }
        let page = OuroAppServicePage(over: window, subject: subject), picker = NSSharingServicePicker(items: OuroAppPages.items(text, url))
        page.picker = picker
        picker.delegate = page
        picker.show(relativeTo: place(in: view), of: view, preferredEdge: .minY)
        return page
    }

    func canText(_ text: String) -> Bool { NSSharingService(named: .composeMessage)?.canPerform(withItems: [text]) == true }

    func compose(_ text: String, to: String?) -> (any OuroAppPage)? {
        guard let window, let service = NSSharingService(named: .composeMessage) else { return nil }
        let page = OuroAppServicePage(over: window, subject: nil)
        page.pick(service)
        service.recipients = to.map { [$0] }
        service.perform(withItems: [text])
        return page
    }

    func open(_ link: URL) async -> Bool { NSWorkspace.shared.open(link) }

    private var window: NSWindow? {
        let app = NSApplication.shared
        return parts.pressedView?.window ?? app.keyWindow ?? app.mainWindow ?? app.windows.first { $0.isVisible && $0.contentView != nil }
    }

    /// The part last pressed, or the middle when it has gone.
    private func place(in view: NSView) -> NSRect {
        if let part = parts.pressedView, part.isDescendant(of: view) {
            let place = part.convert(part.bounds, to: view)
            if !place.isEmpty, place.intersects(view.bounds) { return place }
        }
        return NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    }
}

/// The share menu and what was picked in it, or the text page.
///
/// A service that did its work says "shared", also for Copy and for a draft it gave to Mail, so that never means sent.
@MainActor final class OuroAppServicePage: NSObject, OuroAppPage, @preconcurrency NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    private(set) var said: Result<String, OuroAppFailure>?
    fileprivate var picker: NSSharingServicePicker?
    private weak var window: NSWindow?
    private let subject: String?
    private var service: NSSharingService?
    private var isClosed = false
    /// Since when nothing of the service's has shown over the app in front.
    private var quietSince: ContinuousClock.Instant?

    init(over window: NSWindow, subject: String?) {
        self.window = window
        self.subject = subject
    }

    func pick(_ service: NSSharingService) {
        self.service = service
        service.delegate = self
    }

    /// Not every service says when it's done. Its page is a sheet on the window, or another app in front. Once the app has been in front
    /// for two seconds with no sheet, it has gone. So has a menu that was told to close and said nothing for as long.
    var isOpen: Bool {
        let app = NSApplication.shared
        guard said == nil, let window, window.isVisible || window.isMiniaturized || app.isHidden else { return false }
        guard service == nil ? isClosed : app.isActive && window.attachedSheet == nil else {
            quietSince = nil
            return true
        }
        let since = quietSince ?? .now
        quietSince = since
        return ContinuousClock.now < since + .seconds(2)
    }

    /// A service that was picked has a page of its own, which only the person can close. Until then nothing else opens.
    func close() {
        isClosed = true
        picker?.close()
    }

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if let service { pick(service) } else { said = .success("closed") }
    }

    func sharingServicePicker(_ picker: NSSharingServicePicker, delegateFor service: NSSharingService) -> (any NSSharingServiceDelegate)? { self }

    func sharingService(_ service: NSSharingService, willShareItems items: [Any]) {
        if let subject { service.subject = subject }
    }

    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { said = .success("unknown") }

    func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        said = (error as? CocoaError)?.code == .userCancelled ? .success("closed") : .failure(.refused)
    }

    func sharingService(_ service: NSSharingService, sourceWindowForShareItems items: [Any],
                        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
}
#endif
