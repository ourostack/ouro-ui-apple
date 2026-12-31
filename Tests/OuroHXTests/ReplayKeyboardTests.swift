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
        let kitchen = Kitchen()
        try await on(KitchenPage(kitchen: kitchen), until: "Steps") { try await body(kitchen, $0) }
    }

    /// Shows `page`, waits for the control named `last`, and runs `body`.
    private func on(_ page: some View, until last: String, _ body: (ReplayWindow) async throws -> Void) async throws {
        try await ReplayWindow.runEvents()
        let size = CGSize(width: 640, height: 900)
        let stage = ReplayWindow(AnyView(page).padding(20).frame(width: size.width, height: size.height, alignment: .top).background(.white).ouroTheme(.pearl), size: size)
        for _ in 0..<100 where !stage.nodes.contains(where: { $0.name.hasPrefix(last) }) { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(500))
        let result: Result<Void, any Error>
        do { result = .success(try await body(stage)) } catch { result = .failure(error) }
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

    /// The value VoiceOver hears of what the focus is on.
    private func says(_ stage: ReplayWindow) -> String {
        guard let on = (stage.window.firstResponder as? NSView)?.accessibilityFocusedUIElement as? NSObject else { return "nothing" }
        return ReplayWindow.Node(object: on).value.map { "\($0)" } ?? "no value"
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
            let on = try await walk("Tab", stage)
            #expect(on == Array(Self.stops.dropFirst()) + ["Name", "Save"], "Tab went to \(on)")
            let back = try await walk("Shift+Tab", stage)
            #expect(back == ["Name"] + Array(Self.stops.reversed()), "Shift+Tab went to \(back)")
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
            try await press("Enter", stage)
            #expect(kitchen.pressed == ["Print", "Print"])
            kitchen.pressed = []
            try await tab(to: "Milk", stage)
            try await press("Enter", stage)
            #expect(!kitchen.milk)
            let off = says(stage)
            try await press("Space", stage)
            #expect(kitchen.milk && says(stage) != off, "\(off), then \(says(stage))")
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
            for name in ["Save", "Print", "Milk", "Backups", "Month", "Notes", "Pasta"] {
                try await click(name, stage)
                #expect(spoken(stage) == "Name", "after a click on \(name)")
            }
            #expect(kitchen.pressed == ["Save", "Print", "Pasta"] && kitchen.milk && kitchen.backups && kitchen.view == "month" && kitchen.tab == "notes")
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
                #expect(ring > before + 40, "\(name): \(ring) ring pixels, \(before) before, after a key: \(OuroLastInput.shared.isKey)")
                try await click("Backups", stage)
                try await click("Backups", stage)
                #expect(try ringed(stage) == before, "\(name)'s ring after a click")
            }
        }
    }

    private struct TwoColumns: View {
        var body: some View {
            HStack(alignment: .top, spacing: 20) {
                VStack { OuroButton("One") {}; OuroButton("Two") {} }
                VStack { OuroButton("Three") {}; OuroButton("Four") {} }
            }
        }
    }

    /// In the order the app declares, and not row by row across the screen.
    @Test func tabGoesDownAColumnBeforeTheNext() async throws {
        try await on(TwoColumns(), until: "Four") { stage in
            try await tab(to: "One", stage)
            var seen = [spoken(stage)]
            for _ in 0..<3 { try await press("Tab", stage); seen.append(spoken(stage)) }
            #expect(seen == ["One", "Two", "Three", "Four"], "\(seen)")
        }
    }

    private struct Mixed: View {
        @State private var words = ["", ""]

        var body: some View {
            HStack(alignment: .top, spacing: 20) {
                VStack { OuroTextField("First", text: $words[0]); OuroButton("Under first") {} }
                VStack { TextField("Second", text: $words[1]); OuroButton("Under second") {} }
            }
        }
    }

    /// A text field takes Tab itself, so it has to know what the page declares next too.
    @Test func tabGoesOnFromATextFieldInItsColumn() async throws {
        try await on(Mixed(), until: "Under second") { stage in
            stage.window.makeFirstResponder(nil)
            var seen: [String] = []
            for _ in 0..<5 {
                try await press("Tab", stage)
                let isField = stage.window.firstResponder is NSTextView
                seen.append(isField ? "field" : spoken(stage))
            }
            #expect(seen == ["field", "Under first", "field", "Under second", "field"], "\(seen)")
            try await press("Shift+Tab", stage)
            #expect(spoken(stage) == "Under second")
        }
    }

    private struct Asking: View {
        @State private var open = true

        var body: some View {
            VStack { OuroButton("Behind") {}; OuroButton("Behind too") {} }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ouroDialog("Edit recipe", isPresented: $open, onClose: { _ in }) { OuroButton("Rename") {} } actions: { OuroButton("Done") {} }
        }
    }

    /// Its close button is last and in its top corner, and the page behind has stops of its own.
    @Test func tabGoesRoundADialogBothWays() async throws {
        try await on(Asking(), until: "Done") { stage in
            for _ in 0..<5 where spoken(stage) != "Rename" { try await press("Tab", stage) }
            try #require(spoken(stage) == "Rename")
            var on: [String] = [], back: [String] = []
            for _ in 0..<4 { try await press("Tab", stage); on.append(spoken(stage)) }
            for _ in 0..<4 { try await press("Shift+Tab", stage); back.append(spoken(stage)) }
            #expect(on == ["Done", "Close", "Rename", "Done"], "\(on)")
            #expect(back == ["Rename", "Close", "Done", "Rename"], "\(back)")
        }
    }

    private struct Talk: View {
        var body: some View {
            VStack {
                OuroButton("Before") {}
                OuroMessageList("Conversation") {
                    ForEach(1...12, id: \.self) { number in OuroButton("Reply \(number).") {}.frame(height: 80) }
                }
                .frame(height: 300)
                OuroButton("After") {}
            }
        }
    }

    /// Tab through the messages' controls takes the list to its end, where the button goes away.
    @Test func tabReachesJumpToLatestAndEveryMessagesControl() async throws {
        try await on(Talk(), until: "After") { stage in
            @MainActor func scroller(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap { scroller($0) }.first }
            let list = try #require(stage.window.contentView.flatMap { scroller($0) })
            for _ in 0..<10 where !stage.nodes.contains(where: { $0.name == "Jump to latest" }) {
                let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 150, wheel2: 0, wheel3: 0))
                list.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
                try await Task.sleep(for: .milliseconds(300))
            }
            try #require(stage.nodes.contains { $0.name == "Jump to latest" })
            try await tab(to: "Before", stage)
            var seen: [String] = []
            for _ in 0..<14 { try await press("Tab", stage); seen.append(spoken(stage)) }
            #expect(seen == ["Jump to latest"] + (1...12).map { "Reply \($0)." } + ["After"], "\(seen)")
        }
    }

    private struct Reply: View {
        @Bindable var kitchen: Kitchen

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                OuroButton("Before") {}
                OuroMarkdown("""
                Read [the bread notes](https://ouro.bot/bread) before [the **dough** guide](https://ouro.bot/dough), which says how long to rest it.

                - Then [the oven](https://ouro.bot/oven)

                | Room | More |
                |---|---|
                | Warm | [Proving](https://ouro.bot/proving) |
                """)
                .frame(width: 260, alignment: .leading)
                OuroButton("After") {}
            }
            .environment(\.openURL, OpenURLAction { kitchen.pressed.append($0.lastPathComponent); return .handled })
        }
    }

    @Test func tabReachesEveryLinkInAReplyAndBack() async throws {
        let kitchen = Kitchen()
        try await on(Reply(kitchen: kitchen), until: "After") { stage in
            let blank = try ringed(stage)
            let links = ["bread", "dough", "oven", "proving"], names = ["the bread notes", "the dough guide", "the oven", "Proving"]
            try await tab(to: "Before", stage)
            for (link, name) in zip(links, names) {
                try await press("Tab", stage)
                #expect(spoken(stage).contains(name), "on \(spoken(stage)) for \(name)")
                #expect(try ringed(stage) > blank + 40, "no ring around \(name)")
                try save(stage, "link-\(link)")
                try await press("Enter", stage)
                #expect(kitchen.pressed.last == link, "Return on \(name) opened \(kitchen.pressed)")
            }
            #expect(kitchen.pressed == links)
            try await press("Tab", stage)
            #expect(spoken(stage) == "After")
            for link in links.reversed() {
                try await press("Shift+Tab", stage)
                try await press("Enter", stage)
                #expect(kitchen.pressed.last == link, "Shift+Tab went to \(spoken(stage))")
            }
            try await press("Shift+Tab", stage)
            #expect(spoken(stage) == "Before")
        }
    }

    private struct RingPage: View {
        @Bindable var pantry: Pantry

        var body: some View {
            VStack {
                OuroButton("Before") {}
                OuroRing("Day", selection: $pantry.day, options: ["Monday", "Tuesday", "Wednesday"].map { .init($0, value: $0.lowercased()) })
                OuroButton("After") {}
            }
        }
    }

    @Test func tabReachesARingAndGoesOnFromIt() async throws {
        let pantry = Pantry()
        try await on(RingPage(pantry: pantry), until: "After") { stage in
            try await tab(to: "Before", stage)
            try await press("Tab", stage)
            let ring = spoken(stage)
            try await press("ArrowRight", stage)
            #expect(pantry.day == "tuesday", "after Before, the focus was on \(ring)")
            try await press("Tab", stage)
            #expect(spoken(stage) == "After")
            for _ in 0..<2 { try await press("Shift+Tab", stage) }
            #expect(spoken(stage) == "Before")
        }
    }

    @Test func aClickHidesARingsFocusRing() async throws {
        try await on(RingPage(pantry: Pantry()), until: "After") { stage in
            stage.window.makeFirstResponder(nil)
            try await click("Before", stage)
            let before = try ringed(stage)
            try await tab(to: "Day", stage)
            #expect(try ringed(stage) > before + 40)
            try await click("Before", stage)
            #expect(try ringed(stage) == before && spoken(stage).hasPrefix("Day"))
        }
    }

    @Observable @MainActor final class Pantry {
        var salt = ""
        var day = "monday"
        var eggs = false
        var chat: String?
        var pressed: [String] = []
    }

    private struct PantryPage: View {
        @Bindable var pantry: Pantry

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                OuroSegmentedControl("Off", selection: .constant(""), items: [.init("Never", value: "never", disabled: true)])
                OuroSegmentedControl("Salt", selection: $pantry.salt, items: [.init("None", value: "none", disabled: true), .init("Low", value: "low"), .init("High", value: "high")])
                OuroTabs("Days", selection: $pantry.day, tabs: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"].map { .init($0, value: $0.lowercased()) }) { Text($0) }
                    .frame(width: 260)
                Button("Pressed") { pantry.pressed.append("Pressed") }.buttonStyle(.ouroPress)
                Button { pantry.eggs.toggle() } label: { HStack { OuroCheckboxMark(isOn: pantry.eggs); Text("Eggs") } }.buttonStyle(OuroCheckboxPressStyle())
                OuroConversationList("Chats", items: (1...40).map { .init("Chat \($0).", id: "\($0)") }, selection: $pantry.chat).frame(height: 170)
                OuroButton("Last") {}
            }
        }
    }

    private func inPantry(_ body: (Pantry, ReplayWindow) async throws -> Void) async throws {
        let pantry = Pantry()
        try await on(PantryPage(pantry: pantry), until: "Last") { try await body(pantry, $0) }
    }

    @Test func aRowWithNothingChosenShowsWhereTheKeyboardIs() async throws {
        try await inPantry { pantry, stage in
            stage.window.makeFirstResponder(nil)
            let before = try ringed(stage)
            // The row above it, whose only choice is unavailable, is passed by.
            try await press("Tab", stage)
            #expect(spoken(stage) == "Low")
            #expect(try ringed(stage) > before + 40)
            try await press("Space", stage)
            #expect(pantry.salt == "low")
        }
    }

    @Test func voiceOverHearsEachChoiceAKeyMakes() async throws {
        try await inKitchen { _, stage in
            let post = OuroStopView.Stop.announce
            defer { OuroStopView.Stop.announce = post }
            try await tab(to: "Week", stage)
            var heard: [String] = []
            OuroStopView.Stop.announce = { heard.append(ReplayWindow.Node(object: $0).name) }
            for key in ["ArrowRight", "Home"] { try await press(key, stage) }
            try await press("Tab", stage)
            #expect(heard == ["Month", "Day", "Course"], "\(heard)")
        }
    }

    @Test func aTabAKeyChoosesComesIntoSight() async throws {
        try await inPantry { pantry, stage in
            @MainActor func frame(_ name: String) throws -> CGRect {
                let node = stage.nodes.first { $0.name == name && $0.role != "AXStaticText" }
                return try #require(node).frame
            }
            try await tab(to: "Monday", stage)
            let left = try frame("Monday").minX
            try await press("End", stage)
            try await Task.sleep(for: .milliseconds(600))
            #expect(pantry.day == "friday" && spoken(stage) == "Friday")
            let end = try frame("Friday").maxX
            #expect(end <= left + 261, "Friday ends at \(end), and the row at \(left + 260)")
        }
    }

    @Test func anAppsOwnButtonsInTheKitsPressAreReached() async throws {
        try await inPantry { pantry, stage in
            try await tab(to: "Pressed", stage)
            try await press("Enter", stage)
            #expect(pantry.pressed == ["Pressed"])
            try await press("Tab", stage)
            #expect(spoken(stage) == "Eggs")
            try await press("Enter", stage)
            #expect(!pantry.eggs)
            try await press("Space", stage)
            #expect(pantry.eggs)
        }
    }

    /// Most of the list isn't built until it is scrolled to.
    @Test func tabReachesEveryRowOfALongListAndBack() async throws {
        try await inPantry { _, stage in
            try await tab(to: "Eggs", stage)
            var down: [String] = [], up: [String] = []
            for _ in 0..<41 { try await press("Tab", stage); down.append(spoken(stage)) }
            for _ in 0..<41 { try await press("Shift+Tab", stage); up.append(spoken(stage)) }
            let rows = (1...40).map { "Chat \($0)." }
            #expect(down.map { String($0.prefix { $0 != "." }) } == rows.map { String($0.dropLast()) } + ["Last"], "\(down)")
            #expect(up.map { String($0.prefix { $0 != "." }) } == rows.reversed().map { String($0.dropLast()) } + ["Eggs"], "\(up)")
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

    /// How many pixels are the ring's colour, by the values the page drew: the picture is in the screen's own colours, and
    /// converting them to sRGB moves the ring's blue.
    private func ringed(_ stage: ReplayWindow) throws -> Int {
        let picture = try picture(stage)
        try #require(picture.bitsPerSample == 8 && picture.samplesPerPixel >= 3)
        let color = OuroCheckboxPalette(style: OuroHXStyle(theme: OuroTokens.pearl, scheme: .light, contrast: .standard)).ring
        let ring = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
        let first = picture.bitmapFormat.contains(.alphaFirst) ? 1 : 0
        var pixel = [Int](repeating: 0, count: max(4, picture.samplesPerPixel)), count = 0
        for y in 0..<picture.pixelsHigh {
            for x in 0..<picture.pixelsWide {
                picture.getPixel(&pixel, atX: x, y: y)
                let off = abs(pixel[first] - ring[0]) + abs(pixel[first + 1] - ring[1]) + abs(pixel[first + 2] - ring[2])
                if off < 12 { count += 1 }
            }
        }
        return count
    }
}
#endif
