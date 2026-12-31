#if os(macOS)
import AppKit
import SwiftUI

/// A window nobody sees that behaves as the key window of the active app, so a test can send a component real keys, clicks
/// and assistive-technology presses, and read what happened. The process never takes focus from the person at the Mac.
///
/// The app-wide answers it changes (active, keyboard navigation, where an action with no target goes) last until the process ends.
@MainActor final class ReplayWindow {
    /// One window and one hosting view for the whole process: SwiftUI gives keys to the controls of the first it saw as key, and
    /// not to a later one's.
    private static var looping = false
    private static let host = NSHostingView(rootView: AnyView(EmptyView()))
    private static let shared = ReplayKeyWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
    private static var started = false
    private static var openMenu: NSMenu?
    let window: NSWindow = ReplayWindow.shared
    var menu: NSMenu? { Self.openMenu }
    /// Each key pressed, each menu that opened or closed, what it highlighted and each key the window got since the page
    /// came, in order. A key an open menu takes never reaches the window.
    private static var happened: [String] = []
    private static var began = ContinuousClock.now
    private static var menus: [ObjectIdentifier: Int] = [:]

    private static func note(_ words: String) {
        noteHighlight()
        happened.append("\(Int(began.duration(to: .now) / .milliseconds(1))) ms \(words)")
    }

    private static var follower: Timer?
    private static var highlighted = "nothing"

    /// Notes what the open menu highlights if that changed, before anything else is noted, so the order is the true one (#873).
    nonisolated(unsafe) static var count = 0
    private static func noteHighlight() {
        if let n = openMenu?.items.count, n != count { count = n; note("has \(n) items") }
        let now = openMenu?.highlightedItem?.title ?? "nothing"
        guard let openMenu, now != highlighted else { return }
        highlighted = now
        note("\(number(openMenu)) highlights \(now)")
    }

    /// Looks every 10 ms at what a menu that opened highlights. It leaves the event queue alone, since even a look there could
    /// change how the menu gets its keys.
    private static func follow() {
        highlighted = "nothing"
        follower?.invalidate()
        let timer = Timer(timeInterval: 0.01, repeats: true) { _ in MainActor.assumeIsolated { noteHighlight() } }
        follower = timer
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    /// Which menu, by the order they first opened in.
    private static func number(_ menu: NSMenu?) -> String {
        guard let menu else { return "a menu with no name" }
        let known = menus[ObjectIdentifier(menu)] ?? menus.count + 1
        menus[ObjectIdentifier(menu)] = known
        return "menu \(known)"
    }

    /// Whether a menu is really open, and how it came to be, for a failure to say.
    var menuStory: String {
        let shown = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue }
        return "The menu: \(shown.isEmpty ? "no menu window is" : "\(shown.count) menu window\(shown.count == 1 ? " is" : "s are")") on screen. In order: \(Self.happened.joined(separator: ", "))."
    }

    /// Whether this process has the Mac's keyboard navigation on, without which SwiftUI's buttons take no focus. CI's job turns
    /// it on for its own runner; never change it on a Mac someone uses.
    nonisolated static let keyboardNavigation = CFPreferencesCopyAppValue("AppleKeyboardUIMode" as CFString, kCFPreferencesCurrentApplication) as? Int ?? 0 >= 2

    /// Nobody runs the app's event loop in a test, so this runs one until the process ends. Await it before anything touches
    /// AppKit: starting the app, or posting an event, stops the loop around it, and stopping the outermost ends the whole test
    /// process with exit code 0 and no result. It starts in a timer, and not in a task: the main queue still runs tasks under a
    /// loop a timer started.
    static func runEvents() async throws {
        guard !looping else { return }
        act {
            looping = true
            let app = NSApplication.shared
            while true {
                if let event = app.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.05), inMode: .default, dequeue: true) {
                    // A key goes to the app's key window, which on macOS 26 is none: only the system names it.
                    if event.type == .keyDown || event.type == .keyUp {
                        if event.type == .keyDown { note("the window got key \(event.keyCode)") }
                        shared.sendEvent(event)
                    } else {
                        app.sendEvent(event)
                    }
                }
            }
        }
        while !looping { try await Task.sleep(for: .milliseconds(10)) }
    }

    init(_ page: some View, size: CGSize) {
        window.setContentSize(size)
        (Self.happened, Self.menus, Self.began) = ([], [:], .now)
        Self.host.rootView = AnyView(page.id(UUID()))
        guard !Self.started else { return }
        Self.started = true
        window.isReleasedWhenClosed = false
        window.contentView = Self.host
        window.alphaValue = 0
        actAsKey()
        window.orderBack(nil)
        window.becomeKey()
        window.becomeMain()
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    }

    /// Takes the page away and waits until it has gone, so SwiftUI lets go of its focus before the next one comes.
    func close() async {
        menu?.cancelTracking()
        window.makeFirstResponder(nil)
        Self.host.rootView = AnyView(EmptyView())
        for _ in 0..<20 where !Self.host.subviews.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(200))
    }

    // MARK: Input

    /// Runs `body` from the run loop, as AppKit runs what an event starts, and comes back once it has started.
    static func act(_ body: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: 0, repeats: false) { _ in MainActor.assumeIsolated(body) }
        RunLoop.main.add(timer, forMode: .common)
    }

    func key(_ name: String) throws {
        let parts = name.split(separator: "+").map(String.init)
        guard let last = parts.last, let (code, characters) = Self.keys[last] else { throw ReplayError("no key \(name)") }
        let shift = parts.contains("Shift")
        let typed = shift && last == "Tab" ? "\u{19}" : characters
        Self.note("\(name) pressed")
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: shift ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code)
            NSApp.postEvent(try event.orThrow("no event for \(name)"), atStart: false)
        }
    }

    private static let keys: [String: (UInt16, String)] = [
        "Tab": (48, "\t"), "Space": (49, " "), "Enter": (36, "\r"), "Escape": (53, "\u{1b}"),
        "ArrowDown": (125, "\u{F701}"), "ArrowUp": (126, "\u{F700}"),
    ]

    /// Clicks at a point on screen, in the replay's window or a menu's.
    func click(at screen: CGPoint, in window: NSWindow? = nil) {
        let window = window ?? self.window, point = window.convertPoint(fromScreen: screen)
        Self.act {
            for type in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: 1) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    /// Clicks an open menu's item. Before macOS 27 a menu takes only the system's own events, which move the Mac's real pointer, so
    /// there it runs on GitHub's machines alone.
    func clickMenu(at screen: CGPoint, in menu: NSWindow) async throws {
        if #available(macOS 27, *) { return click(at: screen, in: menu) }
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else {
            throw ReplayError("a click in a menu moves the real pointer before macOS 27, so only CI sends one")
        }
        // Core Graphics counts down from the top of the first screen.
        let at = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.y)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    // MARK: Reading

    /// SwiftUI's accessibility nodes answer NSAccessibility's methods without declaring the protocol, so ask by selector.
    struct Node {
        let object: NSObject

        func answer(_ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
        }
        var role: String { answer("accessibilityRole") as? String ?? "" }
        var name: String {
            [answer("accessibilityLabel"), answer("accessibilityTitle")].lazy
                .compactMap { $0 as? String ?? ($0 as? NSAttributedString)?.string }
                .first { !$0.isEmpty } ?? ""
        }
        var value: Any? { answer("accessibilityValue") }
        var children: [Node] { (answer("accessibilityChildren") as? [NSObject] ?? []).map(Node.init) }
        /// On screen, from the bottom left.
        var frame: CGRect {
            let selector = NSSelectorFromString("accessibilityFrame")
            guard object.responds(to: selector) else { return .null }
            return unsafeBitCast(object.method(for: selector), to: (@convention(c) (NSObject, Selector) -> CGRect).self)(object, selector)
        }
        func perform(_ name: String) -> Bool {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return false }
            return unsafeBitCast(object.method(for: selector), to: (@convention(c) (NSObject, Selector) -> ObjCBool).self)(object, selector).boolValue
        }
        /// This node and everything under it, in order.
        func all(depth: Int = 0) -> [Node] { depth > 60 ? [] : [self] + children.flatMap { $0.all(depth: depth + 1) } }
    }

    var nodes: [Node] { window.contentView.map { Node(object: $0).all() } ?? [] }

    /// Where the control with the keyboard's focus is, on screen.
    var focused: CGRect? {
        guard var view = window.firstResponder as? NSView else { return nil }
        if let editor = view as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView { view = field }
        return view === window.contentView ? nil : window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    // MARK: Acting as the key window

    private func actAsKey() {
        let app = NSApplication.shared, window = window
        let ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        // SwiftUI on a Mac builds its accessibility nodes only once an assistive client asks (the gallery's ActionsRecord).
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")

        let yes: @convention(block) (NSApplication) -> ObjCBool = { _ in true }
        let navigates: @convention(block) (NSApplication) -> ObjCBool = { _ in ObjCBool(ReplayWindow.keyboardNavigation) }
        replace("isActive", with: yes)
        replace("isFullKeyboardAccessEnabled", with: navigates)

        // AppKit finds what an action with no target is for through the app's key window, which this one isn't.
        let find = #selector(NSApplication.target(forAction:to:from:)), send = #selector(NSApplication.sendAction(_:to:from:))
        typealias Find = @convention(c) (NSApplication, Selector, Selector, AnyObject?, AnyObject?) -> AnyObject?
        typealias Send = @convention(c) (NSApplication, Selector, Selector, AnyObject?, AnyObject?) -> ObjCBool
        let found = unsafeBitCast(app.method(for: find), to: Find.self), sent = unsafeBitCast(app.method(for: send), to: Send.self)
        let responder: @MainActor (Selector) -> NSResponder? = { action in
            sequence(first: window.firstResponder ?? window, next: \.nextResponder).first { $0.responds(to: action) }
        }
        let finds: @convention(block) (NSApplication, Selector, AnyObject?, AnyObject?) -> AnyObject? = { app, action, target, sender in
            (target == nil ? MainActor.assumeIsolated { responder(action) } : nil) ?? found(app, find, action, target, sender)
        }
        let sends: @convention(block) (NSApplication, Selector, AnyObject?, AnyObject?) -> ObjCBool = { app, action, target, sender in
            sent(app, send, action, target ?? MainActor.assumeIsolated { responder(action) }, sender)
        }
        replace(NSStringFromSelector(find), with: finds)
        replace(NSStringFromSelector(send), with: sends)

        let center = NotificationCenter.default
        _ = center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated {
                ReplayWindow.note("\(ReplayWindow.number(menu)) opened")
                ReplayWindow.openMenu = menu
                ReplayWindow.follow(); ReplayWindow.note("ITEMS \(menu?.items.map { "\($0.title)|\($0.isSeparatorItem)|\($0.isEnabled)|\($0.isHidden)" } ?? [])")
            }
        }
        _ = center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated {
                ReplayWindow.follower?.invalidate()
                ReplayWindow.note("ITEMS \(menu?.items.map { "\($0.title)|\($0.isSeparatorItem)|\($0.isEnabled)|\($0.isHidden)" } ?? [])")
                ReplayWindow.note("\(ReplayWindow.number(menu)) closed")
                ReplayWindow.openMenu = nil
            }
        }
    }

    private func replace(_ selector: String, with block: Any) {
        guard let method = class_getInstanceMethod(NSApplication.self, NSSelectorFromString(selector)) else { return }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}

struct ReplayError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

extension Optional {
    fileprivate func orThrow(_ words: String) throws -> Wrapped {
        guard let self else { throw ReplayError(words) }
        return self
    }
}

private final class ReplayKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}
#endif
