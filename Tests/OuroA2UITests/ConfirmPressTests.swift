#if os(macOS)
import AppKit
import OuroA2UI
import OuroHX
import SwiftUI
import Testing

/// A confirmed action records how the press that confirmed it arrived, not the one that opened its sheet (core's press-origin
/// rule, ourostack/ouro-ui-core#263; #587). Each test opens the real sheet one way and confirms it another.
@Suite(.serialized) @MainActor struct ConfirmPressTests {
    enum Way { case click, assistiveTechnology }

    @Test(arguments: [(Way.click, Way.assistiveTechnology, A2UIPressOrigin.assistiveTechnology), (.assistiveTechnology, .click, .pointer)])
    func theConfirmingPressSaysHowItArrived(opened: Way, confirmed: Way, origin: A2UIPressOrigin) async throws {
        // SwiftUI on a Mac builds its accessibility nodes only once an assistive client asks (the gallery's ActionsRecord).
        let app = NSApplication.shared, ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")
        defer { _ = app.perform(ask, with: false, with: "AXEnhancedUserInterface") }
        let (plan, data) = try ComposedFieldsTests.plan()
        var presses: [PersonPress] = []
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ComposedSurface(plan, data: data, onPress: { presses.append($0) }, onHandoff: { _, _ in }).ouroTheme(.pearl))
        // A sheet opens only from a window on screen; nobody needs to see it.
        window.alphaValue = 0
        window.orderBack(nil)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.close()
        }

        try await press(try await button("Share recipe", in: window), opened, in: window)
        var sheet: NSWindow?
        for _ in 0..<100 where sheet == nil { try await Task.sleep(for: .milliseconds(50)); sheet = window.attachedSheet }
        let confirm = try #require(sheet, "Share recipe did not open its confirm sheet")
        confirm.alphaValue = 0
        #expect(presses.isEmpty, "it sent before the person confirmed")
        try await press(try await button("Share recipe", in: confirm), confirmed, in: confirm)
        for _ in 0..<100 where presses.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(presses.map(\.action) == ["share_recipe"])
        #expect(presses.first?.confirmed == true)
        #expect(presses.first?.origin == origin, "opened by \(opened), confirmed by \(confirmed)")
    }

    private func press(_ button: NSObject, _ way: Way, in window: NSWindow) async throws {
        switch way {
        case .assistiveTechnology:
            typealias Press = @convention(c) (NSObject, Selector) -> ObjCBool
            let selector = NSSelectorFromString("accessibilityPerformPress")
            #expect(unsafeBitCast(button.method(for: selector), to: Press.self)(button, selector).boolValue)
        case .click:
            // The page lays out and the sheet slides in, and a click needs its button at rest: in one place for half a second.
            var frame = Self.frame(button), still = 0
            for _ in 0..<200 where still < 10 {
                try await Task.sleep(for: .milliseconds(50))
                let now = Self.frame(button)
                still = now == frame ? still + 1 : 0
                frame = now
            }
            let at = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private static func frame(_ button: NSObject) -> NSRect {
        typealias Frame = @convention(c) (NSObject, Selector) -> NSRect
        let selector = NSSelectorFromString("accessibilityFrame")
        return unsafeBitCast(button.method(for: selector), to: Frame.self)(button, selector)
    }

    private func button(_ name: String, in window: NSWindow) async throws -> NSObject {
        for _ in 0..<100 {
            if let content = window.contentView, let found = Self.find(name, in: content) { return found }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try #require(nil, "no button \(name) in the accessibility tree")
    }

    /// SwiftUI's nodes answer NSAccessibility's methods without declaring the protocol, so ask by selector.
    private static func find(_ name: String, in object: NSObject, depth: Int = 0) -> NSObject? {
        func answer(_ selector: String) -> Any? {
            let selector = NSSelectorFromString(selector)
            return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
        }
        if answer("accessibilityRole") as? String == "AXButton", answer("accessibilityLabel") as? String == name { return object }
        guard depth < 64 else { return nil }
        return ((answer("accessibilityChildren") as? [Any]) ?? []).lazy.compactMap { $0 as? NSObject }.compactMap { find(name, in: $0, depth: depth + 1) }.first
    }
}
#endif
