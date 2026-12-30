#if os(macOS)
import AppKit
import SwiftUI

/// `-titledWindow plain`: an AppKit window with a title and a toolbar, whose title Ouro Feel must not take for the app's
/// words. More words in the argument change it: `subtitle`, `edited` (unsaved changes), `untitled` (the title hidden),
/// `buttonless` (no close, minimize or zoom button), `full` (full screen), `foot` (a button over the foot of a page that
/// scrolls), `sheet` (a sheet over a page that scrolls, with a field on it, a label too narrow for its words behind it, and
/// `cut`, the same narrow label on the sheet), and `covered`, which puts the app's own words, the same as the title's, under the toolbar, where Ouro Feel must
/// catch them; `tall` makes them as tall as the toolbar. AppKit, so those words are the window's own child, as its title is.
struct TitledWindow: View {
    static let kind = UserDefaults.standard.string(forKey: "titledWindow")
    @State private var window: NSWindow?

    var body: some View {
        Color.clear.frame(width: 100, height: 100).onAppear {
            guard window == nil else { return }
            let window = Self.make(Set((Self.kind ?? "").split(separator: "-").map(String.init)))
            self.window = window
            for other in NSApp.windows where other !== window { other.orderOut(nil) }
            window.makeKeyAndOrderFront(nil)
            if Self.kind?.contains("full") == true { window.toggleFullScreen(nil) }
            if Self.kind?.contains("sheet") == true { window.beginSheet(Self.sheet(cut: Self.kind?.contains("cut") == true)) }
        }
    }

    private static func label(_ words: String, _ identifier: String, at frame: NSRect) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        label.setAccessibilityIdentifier(identifier)
        label.lineBreakMode = .byTruncatingTail
        label.frame = frame
        return label
    }

    private static func sheet(cut: Bool) -> NSWindow {
        let sheet = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        let field = NSTextField(string: "Two"), page = NSView()
        field.setAccessibilityIdentifier("titled.field")
        // Over "What is cooking" on the page behind.
        field.frame = NSRect(x: 200, y: 90, width: 120, height: 24)
        page.addSubview(field)
        page.addSubview(label("How many", "titled.sheet", at: NSRect(x: 40, y: 92, width: 120, height: 20)))
        if cut { page.addSubview(label("Garlic noodles for the whole street", "titled.sheet.cut", at: NSRect(x: 40, y: 50, width: 120, height: 20))) }
        sheet.contentView = page
        return sheet
    }

    private static func make(_ kinds: Set<String>) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 700, height: 400),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Kitchen"
        window.toolbar = NSToolbar(identifier: "titled")
        window.toolbarStyle = .unified
        let page = NSView()
        window.contentView = page
        if kinds.contains("sheet") { page.addSubview(label("Garlic noodles for the whole street", "titled.behind", at: NSRect(x: 40, y: 40, width: 120, height: 20))) }
        if kinds.contains("foot") || kinds.contains("sheet") {
            let scroll = NSScrollView(), button = NSButton(title: "Cook", target: nil, action: nil)
            scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 3000))
            for view in [scroll, button] { view.translatesAutoresizingMaskIntoConstraints = false; page.addSubview(view) }
            NSLayoutConstraint.activate([scroll.topAnchor.constraint(equalTo: page.topAnchor), scroll.bottomAnchor.constraint(equalTo: page.bottomAnchor),
                                         scroll.leadingAnchor.constraint(equalTo: page.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: page.trailingAnchor),
                                         button.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -20),
                                         button.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 300)])
        }
        func add(_ words: String, _ identifier: String, down: CGFloat, tall: Bool = false) {
            let label = NSTextField(labelWithString: words)
            label.setAccessibilityIdentifier(identifier)
            label.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(label)
            NSLayoutConstraint.activate([label.topAnchor.constraint(equalTo: page.topAnchor, constant: down),
                                         label.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 300)])
            // Accessibility gives a label 1 pt more than its layout on every side.
            if tall { label.bottomAnchor.constraint(equalTo: page.safeAreaLayoutGuide.topAnchor, constant: -1).isActive = true }
        }
        add("What is cooking", "titled.body", down: 200)
        if kinds.contains("covered") { add("Kitchen", kinds.contains("tall") ? "" : "titled.covered", down: kinds.contains("tall") ? 1 : 18, tall: kinds.contains("tall")) }
        if kinds.contains("edited") { window.isDocumentEdited = true }
        if kinds.contains("subtitle") { window.subtitle = "Garlic noodles" }
        if kinds.contains("untitled") { window.titleVisibility = .hidden }
        if kinds.contains("buttonless") {
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = true }
        }
        return window
    }
}
#endif
