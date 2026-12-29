#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

/// The real ring in a window nobody sees, turned with mouse events. At rest it has to look exactly like a new ring made on what
/// the app has. `RingChoiceTests` covers the choosing itself; this covers that the view does as it says.
@Suite(.serialized) @MainActor struct RingWindowTests {
    @Observable final class App {
        var value = "Extra large"
        var values = ["Extra large", "Extra small", "Extra wide", "Extra short"]
        var takes = true
        var isOn = true
        /// In a tab of its own, a ring keeps its state while another tab shows. Without tabs this is nil.
        var tab: Int?
        var scale = 1.0
        var animates = true
        var above = 0.0
        /// Draws the marks itself, on a smaller ring.
        var drawsItsOwn = false
        var asked: [String] = []
    }

    /// Holds the choice as a plain value, as many parents do, so a ring that kept an old binding would read an old choice.
    private struct Field: View {
        let value: String
        let values: [String]
        let drawsItsOwn: Bool
        let pick: (String) -> Void
        var body: some View {
            let selection = Binding(get: { value }, set: pick), options = values.map { OuroRingOption($0, value: $0) }
            if drawsItsOwn {
                OuroRing("Size", selection: selection, options: options, hideLabel: true, diameter: 200) { _, isTop in
                    Circle().fill(isTop ? .red : .gray).frame(width: 50, height: 50)
                }
            } else {
                OuroRing("Size", selection: selection, options: options)
            }
        }
    }

    private struct Page: View {
        let app: App
        var body: some View {
            Group {
                if let tab = app.tab {
                    TabView(selection: .constant(tab)) {
                        field.tag(0).tabItem { Text("Ring") }
                        Text("Another").tag(1).tabItem { Text("Another") }
                    }
                } else {
                    field
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .frame(width: 320, height: 400, alignment: .bottom)
            .transaction { if !app.animates { $0.animation = nil } }
        }

        private var field: some View {
            VStack(spacing: 0) {
                ring
                Color.clear.frame(height: app.above)
            }
        }

        private var ring: some View {
            Field(value: app.value, values: app.values, drawsItsOwn: app.drawsItsOwn) { value in
                app.asked.append(value)
                if app.takes { app.value = value }
            }
            .disabled(!app.isOn)
            .scaleEffect(app.scale, anchor: .bottom)
        }
    }

    /// macOS 26 gives a click to nothing in a window that isn't key, and macOS 27 to nothing in one that only says it is.
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    @MainActor private final class Stage {
        let app = App()
        let window: NSWindow
        /// The mouse's own time, so a drag has the same speed however busy the Mac is.
        private var stamp = 0.0

        init(_ change: (App) -> Void = { _ in }) async throws {
            change(app)
            window = Self.window(app)
            try await wait(0.5)
        }

        static func window(_ app: App) -> NSWindow {
            let size = CGRect(x: 0, y: 0, width: 320, height: 400)
            let window = if #available(macOS 27, *) {
                NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false)
            } else {
                KeyWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false) as NSWindow
            }
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Page(app: app))
            window.alphaValue = 0
            window.orderBack(nil)
            return window
        }

        func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

        /// Sends the mouse to a point this far from the ring's centre, counting down the screen.
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, after: Double = 0) throws {
            stamp = type == .leftMouseDown ? ProcessInfo.processInfo.systemUptime : stamp + after
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 160 + x, y: 140 - y), modifierFlags: [], timestamp: stamp,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
            window.sendEvent(event)
        }

        func tap(_ x: CGFloat, _ y: CGFloat) async throws {
            try mouse(.leftMouseDown, x, y)
            try await wait(0.05)
            try mouse(.leftMouseUp, x, y, after: 0.05)
        }

        /// Drags round the ring from the right, by degrees clockwise.
        func drag(_ degrees: ClosedRange<Double>, back: Bool = true, lift: Bool = true) async throws {
            func at(_ degree: Double) -> (CGFloat, CGFloat) {
                let angle = degree * .pi / 180 * (back ? -1 : 1)
                return (100 * cos(angle), 100 * sin(angle))
            }
            if degrees.lowerBound == 0 { try mouse(.leftMouseDown, 100, 0) }
            for degree in stride(from: degrees.lowerBound + 12, through: degrees.upperBound, by: 12) {
                try await wait(0.016)
                try mouse(.leftMouseDragged, at(degree).0, at(degree).1, after: 0.016)
            }
            if lift { try mouse(.leftMouseUp, at(degrees.upperBound).0, at(degrees.upperBound).1) }
        }

        /// How many pixels differ between this ring and a new one on `value`.
        func difference(from value: String) async throws -> Int {
            let fresh = App()
            (fresh.value, fresh.values, fresh.isOn, fresh.tab, fresh.scale, fresh.drawsItsOwn) = (value, app.values, app.isOn, app.tab, app.scale, app.drawsItsOwn)
            let other = Self.window(fresh)
            defer { other.close() }
            try await wait(0.5)
            let one = try pixels(window), two = try pixels(other)
            try #require(one.count == two.count)
            return Self.difference(one, two)
        }

        static func difference(_ one: [UInt8], _ two: [UInt8]) -> Int { zip(one, two).count { abs(Int($0) - Int($1)) > 60 } }

        func pixels(_ window: NSWindow) throws -> [UInt8] {
            let view = try #require(window.contentView)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let data = try #require(image.bitmapData)
            return Array(UnsafeBufferPointer(start: data, count: image.bytesPerRow * image.pixelsHigh))
        }

        /// At rest the ring looks like a new one on what the app has, and not like one on another choice.
        func isOnTheApps(_ step: String) async throws {
            try await wait(3)
            let same = try await difference(from: app.value)
            let other = try await difference(from: try #require(app.values.first { $0 != app.value }))
            #expect(same * 10 < other, "\(step): \(same) of its bytes differ from a ring on \(app.value), and \(other) from one on another choice; it asked for \(app.asked)")
        }
    }

    /// A ring that only jumped to its stop would show two pictures: where it was, and where it went.
    @Test(arguments: [true, false]) func aTapTurnsTheRingFrameByFrame(_ animates: Bool) async throws {
        let stage = try await Stage { $0.animates = animates }
        defer { stage.window.close() }
        try await stage.tap(0, 90)
        var pictures: Set<[UInt8]> = []
        for _ in 0..<20 {
            pictures.insert(try stage.pixels(stage.window))
            try await stage.wait(0.02)
        }
        #expect(pictures.count >= 5, "it was drawn in \(pictures.count) places")
    }

    /// Pictures from the flick on, so a ring that stopped, swung back to the old choice and came again is seen doing it.
    @Test func aFlickStaysWhereItStops() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        try await stage.drag(0...96)
        let lifted = stage.app.asked.count
        var pictures: [[UInt8]] = []
        for _ in 0..<100 {
            pictures.append(try stage.pixels(stage.window))
            try await stage.wait(0.05)
        }
        try await stage.isOnTheApps("a flick")
        #expect(stage.app.asked.count > lifted, "the flick never coasted, so this proves nothing")
        #expect(zip(stage.app.asked, stage.app.asked.dropFirst()).allSatisfy { $0 != $1 }, "\(stage.app.asked)")
        let last = try #require(pictures.last)
        let there = pictures.map { Stage.difference($0, last) < 200 }
        // Still for four pictures is stopped: the spring swings through its stop faster than that.
        let stopped = try #require(there.indices.dropLast(3).first { there[$0...($0 + 3)].allSatisfy { $0 } })
        #expect(there[stopped...].allSatisfy { $0 }, "it left its stop again")
    }

    @Test func aRingTurnedOffMidFlickStopsChoosing() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        try await stage.drag(0...96)
        stage.app.isOn = false
        try await stage.wait(0.05)
        let asked = stage.app.asked
        try await stage.isOnTheApps("turned off")
        #expect(stage.app.asked == asked)
    }

    /// Half the size, from the bottom, puts the centre 70 points up and the thing on the right about 45 across.
    @Test func aTapOnASmallerRingChoosesWhatIsUnderIt() async throws {
        let stage = try await Stage { $0.scale = 0.5 }
        defer { stage.window.close() }
        try await stage.tap(45, 70)
        try await stage.isOnTheApps("half the size")
        #expect(stage.app.asked == ["Extra small"])
    }

    /// The centre is 100 points up on this ring, and its things' centres 75 from it.
    @Test func anAppsOwnMarksTurnAndChooseAsTheRingsDo() async throws {
        let stage = try await Stage { $0.drawsItsOwn = true }
        defer { stage.window.close() }
        try await stage.tap(75, 40)
        try await stage.isOnTheApps("an app's own marks")
        #expect(stage.app.asked == ["Extra small"])
    }

    @Test func theRingGoesWhereTheAppSetsItAndBackWhenRefused() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        stage.app.value = "Extra wide"
        try await stage.isOnTheApps("set by the app")
        stage.app.takes = false
        try await stage.tap(100, 0)
        try await stage.isOnTheApps("refused")
        #expect(stage.app.asked == ["Extra short"])
    }

    /// 56 points from the centre is inside the empty middle and on the inner end of the mark on the right.
    @Test func theInnerEndOfAWideMarkCanBePressed() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        try await stage.tap(56, 0)
        try await stage.isOnTheApps("the inner end")
        #expect(stage.app.asked == ["Extra small"])
        try await stage.tap(0, 10)
        try await stage.wait(1)
        #expect(stage.app.asked == ["Extra small"])
    }

    @Test(arguments: [true, false]) func aTouchTheRingChangedUnderDoesNothingMore(_ turnsOff: Bool) async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        try await stage.drag(0...24, lift: false)
        if turnsOff { stage.app.isOn = false } else { stage.app.values = ["New", "Extra large"] }
        try await stage.wait(0.1)
        // Again, as a list that loads in two steps does.
        if !turnsOff { stage.app.values = ["New", "Extra large", "Extra small"] }
        try await stage.wait(0.1)
        try await stage.drag(24...96)
        try await stage.isOnTheApps("changed under a touch")
        #expect(stage.app.asked.isEmpty)
        stage.app.isOn = true
        try await stage.wait(0.1)
        try await stage.tap(turnsOff ? 90 : 78, turnsOff ? 0 : 45)
        try await stage.isOnTheApps("touched again")
        #expect(stage.app.asked == ["Extra small"])
    }

    /// A Mac's VoiceOver hears a slider with the chosen thing's name, and its up and down go round the ring.
    @Test func voiceOverMovesASliderThatSaysWhatIsChosen() async throws {
        let app = NSApplication.shared, ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")
        defer { _ = app.perform(ask, with: false, with: "AXEnhancedUserInterface") }
        let stage = try await Stage()
        defer { stage.window.close() }
        func slider() throws -> ReplayWindow.Node {
            let nodes = ReplayWindow.Node(object: try #require(stage.window.contentView)).all()
            return try #require(nodes.first { $0.role == "AXSlider" }, "\(nodes.map { "\($0.role) \($0.name)" })")
        }
        #expect(try slider().name == "Size")
        #expect(try slider().answer("accessibilityValueDescription") as? String == "Extra large")
        for (action, value) in [("Increment", "Extra small"), ("Decrement", "Extra large"), ("Decrement", "Extra short"), ("Increment", "Extra large")] {
            #expect(try slider().perform("accessibilityPerform\(action)"))
            try await stage.wait(0.5)
            #expect(stage.app.value == value, "\(action); it asked for \(stage.app.asked)")
            #expect(try slider().answer("accessibilityValueDescription") as? String == value)
        }
    }

    @Test func aRingWithNothingChosenIsBelowTheFirstThing() async throws {
        let app = NSApplication.shared, ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = app.perform(ask, with: true, with: "AXEnhancedUserInterface")
        defer { _ = app.perform(ask, with: false, with: "AXEnhancedUserInterface") }
        let stage = try await Stage { $0.value = "Gone" }
        defer { stage.window.close() }
        func value() throws -> Double? {
            let nodes = ReplayWindow.Node(object: try #require(stage.window.contentView)).all()
            return (try #require(nodes.first { $0.role == "AXSlider" }).answer("accessibilityValue") as? NSNumber)?.doubleValue
        }
        #expect(try value() == -1)
        stage.app.value = "Extra large"
        try await stage.wait(0.5)
        #expect(try value() == 0)
    }

    /// Blue is only on the top mark, and the first dark row is the ring's name.
    @Test func aPageThatMovesTheRingMovesItInOnePiece() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        func rows() throws -> (name: Int, mark: Int) {
            let bytes = try stage.pixels(stage.window), high = Int(try #require(stage.window.contentView).bounds.height)
            let view = try #require(stage.window.contentView)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            let across = image.bytesPerRow, tall = image.pixelsHigh, each = image.bitsPerPixel / 8
            func first(_ holds: (Int, Int, Int, Int) -> Bool) throws -> Int {
                try #require((0..<tall).first { row in
                    stride(from: row * across, to: row * across + image.pixelsWide * each, by: each).contains {
                        holds(Int(bytes[$0]), Int(bytes[$0 + 1]), Int(bytes[$0 + 2]), Int(bytes[$0 + 3]))
                    }
                }) * high / tall
            }
            return (try first { _, _, _, alpha in alpha > 128 }, try first { red, _, blue, alpha in alpha > 128 && blue - red > 90 })
        }
        let still = try rows()
        withAnimation(.linear(duration: 0.6)) { stage.app.above = 40 }
        var between = 0
        for _ in 0..<30 {
            try await stage.wait(0.02)
            let now = try rows()
            if now.name < still.name - 5, now.name > still.name - 35 { between += 1 }
            #expect(abs((now.mark - now.name) - (still.mark - still.name)) <= 3, "the name is at \(now.name) and the mark at \(now.mark)")
        }
        #expect(between > 0, "nothing was seen on its way, so this proves nothing")
    }

    @Test func aRingThatComesBackIsOnTheAppsChoice() async throws {
        let stage = try await Stage { $0.tab = 0 }
        defer { stage.window.close() }
        stage.app.takes = false
        try await stage.drag(0...96)
        #expect(!stage.app.asked.isEmpty, "the drag missed the ring, so this proves nothing")
        stage.app.tab = 1
        try await stage.wait(0.3)
        stage.app.tab = 0
        try await stage.isOnTheApps("back on screen")
    }
}
#endif
