#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// Tab, the pressing keys, the ring and clicks, on the kit's own controls in a Mac window with real input. CI runs these with the
/// Mac's keyboard navigation setting on and again with it off, as a Mac comes.
extension ReplayKitTests {
    @Observable @MainActor final class Kitchen {
        var name = "Lemon orzo"
        var milk = false
        var backups = false
        var view = "week"
        var tab = "steps"
        var course: String? = "main"
        var chat: String? = "b"
        var pressed: [String] = []
    }

    private struct KitchenPage: View {
        @Bindable var kitchen: Kitchen

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                OuroTextField("Name", text: $kitchen.name)
                HStack(spacing: 16) {
                    OuroButton("Save") { kitchen.pressed.append("Save") }
                    OuroButton("Unavailable") {}.disabled(true)
                    OuroButton("Share", shape: .pill) { kitchen.pressed.append("Share") }
                    OuroButton("Hidden") {}.hidden()
                    Button("Print") { kitchen.pressed.append("Print") }.buttonStyle(.ouro(.outline))
                }
                OuroCheckbox("Milk", isOn: $kitchen.milk)
                OuroSwitch("Backups", isOn: $kitchen.backups)
                OuroSegmentedControl("View", selection: $kitchen.view, items: [.init("Day", value: "day"), .init("Week", value: "week"), .init("Month", value: "month")])
                OuroSelect("Course", selection: $kitchen.course, options: [.init("Starter", value: "starter"), .init("Main", value: "main")])
                OuroItem("Pasta", onPress: { kitchen.pressed.append("Pasta") })
                OuroCard("Soup", onPress: { kitchen.pressed.append("Soup") }) { Text("Tomato") }
                OuroConversationList("Chats", items: [.init("Ann", id: "a"), .init("Bo", id: "b"), .init("Cy", id: "c")], selection: $kitchen.chat)
                    .frame(height: 170)
                OuroTabs("Recipe", selection: $kitchen.tab, tabs: [.init("Steps", value: "steps"), .init("Notes", value: "notes")]) { Text($0) }
            }
        }
    }

    private static let stops = ["Name", "Save", "Share", "Print", "Milk", "Backups", "Week", "Course", "Pasta", "Soup", "Ann", "Bo", "Cy", "Steps"]

    private func inKitchen(_ body: (Kitchen, ReplayWindow) async throws -> Void) async throws {
        try await ReplayWindow.runEvents()
        let kitchen = Kitchen(), size = CGSize(width: 640, height: 900)
        let stage = ReplayWindow(AnyView(KitchenPage(kitchen: kitchen)).padding(20).frame(width: size.width, height: size.height, alignment: .top).background(.white).ouroTheme(.pearl), size: size)
        for _ in 0..<100 where !stage.nodes.contains(where: { $0.name == "Steps" }) { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(500))
        let result: Result<Void, any Error>
        do { result = .success(try await body(kitchen, stage)) } catch { result = .failure(error) }
        await stage.close()
        try result.get()
    }

    private func press(_ key: String, _ stage: ReplayWindow) async throws {
        try stage.key(key)
        try await Task.sleep(for: .milliseconds(250))
    }

    /// What VoiceOver's focus is on, as the window tells it.
    private func spoken(_ stage: ReplayWindow) -> String {
        guard let responder = stage.window.firstResponder as? NSView else { return "nothing" }
        if let editor = responder as? NSTextView { return editor.string == "Lemon orzo" ? "Name" : editor.string }
        guard let on = responder.accessibilityFocusedUIElement as? NSObject else { return "nothing" }
        // With keyboard navigation on, SwiftUI's own focus is inside the window's content view, which also answers with none.
        guard on !== stage.window.contentView else { return "nothing" }
        return ReplayWindow.Node(object: on).name
    }

    /// Presses Tab until `name` has the focus.
    private func tab(to name: String, _ stage: ReplayWindow) async throws {
        stage.window.makeFirstResponder(nil)
        for _ in 0..<20 where spoken(stage).hasPrefix(name) == false { try await press("Tab", stage) }
        try #require(spoken(stage).hasPrefix(name), "Tab never reached \(name)")
    }

    private func click(_ name: String, _ stage: ReplayWindow) async throws {
        let node = try #require(stage.nodes.first { $0.name.hasPrefix(name) && $0.role != "AXStaticText" && $0.role != "AXGroup" })
        stage.click(at: CGPoint(x: node.frame.midX, y: node.frame.midY))
        try await Task.sleep(for: .milliseconds(400))
    }

    private func walk(_ key: String, _ stage: ReplayWindow) async throws -> [String] {
        var seen: [String] = []
        for _ in 0..<Self.stops.count + 1 {
            try await press(key, stage)
            let name = spoken(stage)
            seen.append(Self.stops.first { name.hasPrefix($0) } ?? name)
        }
        return seen
    }

    @Test func tabReachesEveryControlInOrderAndBack() async throws {
        try await inKitchen { _, stage in
            try await tab(to: "Name", stage)
            #expect(try await walk("Tab", stage) == Array(Self.stops.dropFirst()) + ["Name", "Save"])
            #expect(try await walk("Shift+Tab", stage) == ["Name"] + Array(Self.stops.reversed()))
        }
    }

    @Test func keysPressTheFocusedControl() async throws {
        try await inKitchen { kitchen, stage in
            for name in ["Save", "Pasta", "Soup"] {
                try await tab(to: name, stage)
                try await press("Space", stage)
                try await press("Enter", stage)
                #expect(kitchen.pressed == [name, name])
                kitchen.pressed = []
            }
            // An app's own button in the kit's style.
            try await tab(to: "Print", stage)
            try await press("Space", stage)
            #expect(kitchen.pressed == ["Print"])
            kitchen.pressed = []
            try await tab(to: "Milk", stage)
            try await press("Enter", stage)
            #expect(!kitchen.milk)
            try await press("Space", stage)
            #expect(kitchen.milk)
            try await tab(to: "Backups", stage)
            try await press("Space", stage)
            #expect(kitchen.backups)
            try await tab(to: "Week", stage)
            try await press("ArrowRight", stage)
            #expect(kitchen.view == "month" && spoken(stage) == "Month")
            try await press("ArrowRight", stage)
            #expect(kitchen.view == "day")
            try await press("End", stage)
            #expect(kitchen.view == "month")
            try await tab(to: "Steps", stage)
            try await press("ArrowRight", stage)
            #expect(kitchen.tab == "notes" && spoken(stage) == "Notes")
            try await press("Home", stage)
            #expect(kitchen.tab == "steps")
            // The list moves the focus itself, from its own handler around the rows.
            try await tab(to: "Ann", stage)
            try await press("ArrowDown", stage)
            #expect(spoken(stage).hasPrefix("Bo"))
            try await press("End", stage)
            #expect(spoken(stage).hasPrefix("Cy"))
            try await press("Enter", stage)
            #expect(kitchen.chat == "c")
        }
    }

    @Test func aClickLeavesTheTextFieldItsFocus() async throws {
        try await inKitchen { kitchen, stage in
            try await tab(to: "Name", stage)
            for name in ["Save", "Milk", "Month", "Notes", "Pasta"] {
                try await click(name, stage)
                #expect(spoken(stage) == "Name", "after a click on \(name)")
            }
            #expect(kitchen.pressed == ["Save", "Pasta"] && kitchen.milk && kitchen.view == "month" && kitchen.tab == "notes")
        }
    }

    @Test func theRingShowsAfterAKeyAndAClickHidesIt() async throws {
        try await inKitchen { _, stage in
            for name in ["Save", "Share", "Milk", "Backups", "Week", "Course", "Pasta", "Soup", "Ann", "Steps"] {
                stage.window.makeFirstResponder(nil)
                try await click("Backups", stage)
                try await click("Backups", stage)
                let before = try ringed(stage)
                try await tab(to: name, stage)
                let ring = try ringed(stage)
                try save(stage, "ring-\(name)")
                #expect(ring > before + 60, "\(name): \(ring) ring pixels, \(before) before")
                try await click("Backups", stage)
                try await click("Backups", stage)
                #expect(try ringed(stage) == before, "\(name)'s ring after a click")
            }
        }
    }

    private func picture(_ stage: ReplayWindow) throws -> NSBitmapImageRep {
        let view = try #require(stage.window.contentView)
        let picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture
    }

    private func save(_ stage: ReplayWindow, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["OURO_REPLAY_SHOTS"] else { return }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try picture(stage).representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
    }

    /// How many pixels are the ring's colour.
    private func ringed(_ stage: ReplayWindow) throws -> Int {
        let picture = try picture(stage)
        let ring = OuroCheckboxPalette(style: OuroHXStyle(theme: OuroTokens.pearl, scheme: .light, contrast: .standard)).ring
        var count = 0
        for y in 0..<picture.pixelsHigh {
            for x in 0..<picture.pixelsWide {
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let red: Float = abs(Float(color.redComponent) - ring.red)
                let green: Float = abs(Float(color.greenComponent) - ring.green)
                let blue: Float = abs(Float(color.blueComponent) - ring.blue)
                if red + green + blue < 0.06 { count += 1 }
            }
        }
        return count
    }
}
#endif
