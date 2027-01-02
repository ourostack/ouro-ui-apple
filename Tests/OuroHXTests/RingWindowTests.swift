#if os(macOS)
import AppKit
import OuroHX
import OuroTestReading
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
        /// Set here because CI's Macs have Reduce Motion on.
        var reduces = false
        var above = 0.0
        /// Draws the marks itself, on a smaller ring.
        var drawsItsOwn = false
        var lit = true
        var grown = false
        var asked: [String] = []
    }

    /// Holds the choice as a plain value, as many parents do, so a ring that kept an old binding would read an old choice.
    private struct Field: View {
        let value: String
        let values: [String]
        let drawsItsOwn: Bool
        let lit: Bool
        let grown: Bool
        let pick: (String) -> Void
        var body: some View {
            let selection = Binding(get: { value }, set: pick), options = values.map { OuroRingOption($0, value: $0) }
            if drawsItsOwn {
                OuroRing("Size", selection: selection, options: options, hideLabel: true, diameter: 200) { option, isTop in
                    let colour: Color = switch option.value {
                    case "Extra large": .init(.sRGB, red: 1, green: 0, blue: 0)
                    case "Extra small": .init(.sRGB, red: 0, green: 0.8, blue: 0)
                    default: .init(.sRGB, red: 0, green: 0, blue: 1)
                    }
                    let small: CGFloat = isTop ? 50 : 30, wide: CGFloat = grown ? small + 30 : small
                    Circle().fill(colour).opacity(lit ? 1 : 0.2).frame(width: wide, height: wide)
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
            .environment(\._accessibilityReduceMotion, app.reduces)
        }

        private var field: some View {
            VStack(spacing: 0) {
                ring
                Color.clear.frame(height: app.above)
            }
        }

        private var ring: some View {
            Field(value: app.value, values: app.values, drawsItsOwn: app.drawsItsOwn, lit: app.lit, grown: app.grown) { value in
                app.asked.append(value)
                if app.takes { app.value = value }
            }
            .disabled(!app.isOn)
            .scaleEffect(app.scale, anchor: .bottom)
        }
    }

    /// macOS 26 gives no click to a view that can take the keyboard while its window isn't key, and this window never is. There
    /// the Mac gallery's `RingKeyboardTests` click and drag for real.
    nonisolated static var takesClicks: Bool { if #available(macOS 27, *) { true } else { false } }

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
            let window = NSWindow(contentRect: size, styleMask: [.borderless], backing: .buffered, defer: false)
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

        /// A point's red, green, blue and alpha, given from the bottom left.
        func colour(_ x: Int, _ y: Int) throws -> [Int] {
            let view = try #require(window.contentView), bytes = try pixels(window)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            let high = Int(view.bounds.height), each = image.bitsPerPixel / 8
            let scale = image.pixelsHigh / high
            let row = (high - y) * scale, column = x * scale
            let at = row * image.bytesPerRow + column * each
            return bytes[at..<(at + 4)].map(Int.init)
        }

        /// At rest the ring looks exactly like a new one on what the app has, down to its keyboard outline.
        func isOnTheApps(_ step: String) async throws {
            try await wait(3)
            let same = try await difference(from: app.value)
            #expect(same < 200, "\(step): \(same) of its bytes differ from a ring on \(app.value); it asked for \(app.asked)")
            let other = try await difference(from: try #require(app.values.first { $0 != app.value }))
            #expect(other > 200, "a ring on another choice looks the same, so this proves nothing")
        }
    }

    /// A ring that only jumped to its stop would show two pictures: where it was, and where it went.
    @Test(.enabled(if: RingWindowTests.takesClicks), arguments: [true, false]) func aTapTurnsTheRingFrameByFrame(_ animates: Bool) async throws {
        let stage = try await Stage { $0.animates = animates }
        defer { stage.window.close() }
        // Every turn is judged, the first included, unless a busy Mac took under two pictures while the ring had to be
        // moving. Most of those show it in a new place, or it stood still part-way, whether or not it caught up later.
        var judged = 0
        for turn in 1...6 where turn <= 3 || judged < 2 {
            stage.app.asked = []
            try stage.mouse(.leftMouseDown, 0, 90)
            try await stage.wait(0.05)
            // Before the mouse lifts, because the turn begins while that is handled.
            let lifted = ContinuousClock.now
            try stage.mouse(.leftMouseUp, 0, 90, after: 0.05)
            var pictures: Set<[UInt8]> = [], moving: Set<[UInt8]> = [], early = 0
            for _ in 0..<20 {
                let picture = try stage.pixels(stage.window)
                pictures.insert(picture)
                if lifted.duration(to: .now) < .seconds(0.4) {
                    early += 1
                    moving.insert(picture)
                }
                try await stage.wait(0.02)
            }
            try #require(stage.app.asked.count == 1, "the tap asked for \(stage.app.asked)")
            if early >= 2 {
                judged += 1
                #expect(pictures.count > early, "turn \(turn) was drawn in \(pictures.count) places, \(early) pictures early")
                #expect(moving.count * 2 > early, "turn \(turn) stood still: \(early) pictures early, in \(moving.count) places")
            }
            try await stage.wait(2)
        }
        #expect(judged >= 2, "this Mac was too busy to judge the ring by, so this proves nothing")
    }

    /// Pictures from the flick on, so a ring that stopped, swung back to the old choice and came again is seen doing it.
    @Test(.enabled(if: RingWindowTests.takesClicks)) func aFlickStaysWhereItStops() async throws {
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

    @Test(.enabled(if: RingWindowTests.takesClicks)) func aFlickDoesNotCoastUnderReduceMotion() async throws {
        let stage = try await Stage { $0.reduces = true }
        defer { stage.window.close() }
        try await stage.drag(0...96)
        let asked = stage.app.asked
        #expect(!asked.isEmpty, "the drag missed the ring, so this proves nothing")
        try await stage.isOnTheApps("reduced")
        #expect(stage.app.asked == asked)
    }

    @Test(.enabled(if: RingWindowTests.takesClicks)) func aRingTurnedOffMidFlickStopsChoosing() async throws {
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
    @Test(.enabled(if: RingWindowTests.takesClicks)) func aTapOnASmallerRingChoosesWhatIsUnderIt() async throws {
        let stage = try await Stage { $0.scale = 0.5 }
        defer { stage.window.close() }
        try await stage.tap(45, 70)
        try await stage.isOnTheApps("half the size")
        #expect(stage.app.asked == ["Extra small"])
    }

    /// The centre is 100 points up on this ring, and its things' centres 75 from it.
    @Test(.enabled(if: RingWindowTests.takesClicks)) func anAppsOwnMarksTurnAndChooseAsTheRingsDo() async throws {
        let stage = try await Stage { $0.drawsItsOwn = true }
        defer { stage.window.close() }
        // Red is at the top. Only the one at the top is wide enough to reach 20 points from its middle.
        var top = try stage.colour(180, 175)
        #expect(top[0] > 150 && top[1] < 100, "\(top)")
        #expect(try stage.colour(235, 120)[3] < 50, "the one on the right is drawn as the one at the top")
        try await stage.tap(75, 40)
        try await stage.isOnTheApps("an app's own marks")
        #expect(stage.app.asked == ["Extra small"])
        top = try stage.colour(180, 175)
        #expect(top[1] > 120 && top[0] < 130, "green isn't at the top: \(top)")
    }

    @Test func anAnimationInAnAppsOwnMarkPlays() async throws {
        let stage = try await Stage { $0.drawsItsOwn = true }
        defer { stage.window.close() }
        withAnimation(.linear(duration: 0.6)) { stage.app.lit = false }
        var seen: [Int] = []
        for _ in 0..<30 {
            try await stage.wait(0.02)
            seen.append(try stage.colour(160, 175)[3])
        }
        #expect(seen.contains { (80...220).contains($0) }, "it jumped: \(seen)")
    }

    /// Red is only on the top mark, whose centre is on the middle of the window.
    @Test func anAppsOwnMarkGrowsFromItsMiddle() async throws {
        let stage = try await Stage { $0.drawsItsOwn = true }
        defer { stage.window.close() }
        func edges() throws -> (left: Int, right: Int) {
            let view = try #require(stage.window.contentView), bytes = try stage.pixels(stage.window)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            let each = image.bitsPerPixel / 8, scale = image.pixelsHigh / Int(view.bounds.height)
            let row = (Int(view.bounds.height) - 175) * scale * image.bytesPerRow
            let red = (0..<image.pixelsWide).filter { bytes[row + $0 * each] > 150 && bytes[row + $0 * each + 2] < 100 }
            return (try #require(red.first) / scale, try #require(red.last) / scale)
        }
        let still = try edges()
        var between = 0
        // A busy Mac can miss a whole change, so it grows and shrinks until it is seen on its way.
        for change in 1...8 where between == 0 {
            withAnimation(.linear(duration: 0.6)) { stage.app.grown = change % 2 == 1 }
            for _ in 0..<40 {
                try await stage.wait(0.02)
                let now = try edges(), wide = now.right - now.left
                if wide > still.right - still.left + 5, wide < still.right - still.left + 20 { between += 1 }
                #expect(abs(now.left + now.right - 319) <= 3, "it is drawn from \(now.left) to \(now.right)")
            }
        }
        #expect(between > 0, "nothing was seen on its way, so this proves nothing")
    }

    @Test(.enabled(if: RingWindowTests.takesClicks)) func theRingGoesWhereTheAppSetsItAndBackWhenRefused() async throws {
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
    @Test(.enabled(if: RingWindowTests.takesClicks)) func theInnerEndOfAWideMarkCanBePressed() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        try await stage.tap(56, 0)
        try await stage.isOnTheApps("the inner end")
        #expect(stage.app.asked == ["Extra small"])
        try await stage.tap(0, 10)
        try await stage.wait(1)
        #expect(stage.app.asked == ["Extra small"])
    }

    @Test(.enabled(if: RingWindowTests.takesClicks), arguments: [true, false]) func aTouchTheRingChangedUnderDoesNothingMore(_ turnsOff: Bool) async throws {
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
        AssistiveReading.begin()
        defer { AssistiveReading.end() }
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
        AssistiveReading.begin()
        defer { AssistiveReading.end() }
        let stage = try await Stage { $0.value = "Gone" }
        defer { stage.window.close() }
        func slider() throws -> ReplayWindow.Node {
            let page = ReplayWindow.Node(object: try #require(stage.window.contentView))
            return try #require(page.all().first { $0.role == "AXSlider" })
        }
        func value() throws -> Double? { (try slider().answer("accessibilityValue") as? NSNumber)?.doubleValue }
        #expect(try value() == -1)
        #expect(try slider().answer("accessibilityValueDescription") as? String == "No selection")
        stage.app.value = "Extra large"
        try await stage.wait(0.5)
        #expect(try value() == 0)
    }

    /// Tests run side by side, and the setting that makes SwiftUI build a page's nodes is the whole app's (#1064).
    @Test func aRingIsStillReadWhenAnotherReaderEnds() async throws {
        AssistiveReading.begin()
        defer { AssistiveReading.end() }
        let stage = try await Stage()
        defer { stage.window.close() }
        AssistiveReading.begin()
        AssistiveReading.end()
        try await stage.wait(0.5)
        let nodes = ReplayWindow.Node(object: try #require(stage.window.contentView)).all()
        #expect(nodes.contains { $0.role == "AXSlider" }, "\(nodes.map { "\($0.role) \($0.name)" })")
    }

    /// Blue is only on the top mark, and the first dark row is the ring's name.
    @Test func aPageThatMovesTheRingMovesItInOnePiece() async throws {
        let stage = try await Stage()
        defer { stage.window.close() }
        func rows() throws -> (name: Int, mark: Int) {
            let view = try #require(stage.window.contentView), bytes = try stage.pixels(stage.window)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            let each = image.bitsPerPixel / 8, scale = image.pixelsHigh / Int(view.bounds.height)
            var name: Int?, mark: Int?
            for row in 0..<image.pixelsHigh where mark == nil {
                for column in 0..<image.pixelsWide {
                    let at = row * image.bytesPerRow + column * each
                    let red = Int(bytes[at]), blue = Int(bytes[at + 2]), alpha = bytes[at + 3]
                    guard alpha > 128 else { continue }
                    if name == nil { name = row / scale }
                    if blue - red > 90 { mark = row / scale }
                }
            }
            return (try #require(name), try #require(mark))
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

    @Test(.enabled(if: RingWindowTests.takesClicks)) func aRingThatComesBackIsOnTheAppsChoice() async throws {
        let stage = try await Stage { $0.tab = 0 }
        defer { stage.window.close() }
        stage.app.takes = false
        // The first drag settles, for a picture with whatever keyboard outline a click gives.
        try await stage.drag(0...96)
        // A flick the app refuses coasts, settles and then turns back.
        try await stage.wait(6)
        let before = try stage.pixels(stage.window)
        stage.app.asked = []
        try await stage.drag(0...96)
        #expect(!stage.app.asked.isEmpty, "the drag missed the ring, so this proves nothing")
        stage.app.tab = 1
        try await stage.wait(0.3)
        #expect(Stage.difference(before, try stage.pixels(stage.window)) > 200, "the ring never left, so this proves nothing")
        stage.app.tab = 0
        try await stage.wait(3)
        let back = Stage.difference(before, try stage.pixels(stage.window))
        #expect(back < 200, "\(back) of its bytes differ from before it left; it asked for \(stage.app.asked)")
    }
}
#endif
