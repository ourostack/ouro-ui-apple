import OuroHX
import OuroHXTesting
import UIKit
import XCTest

/// Core's same-screen rule (ouro-ui-core's `standard/hx/same-screen.md`): a native screen reads as its web version.
/// Apple's kit runs core's list journey on the gallery's list screen (`-journey list`, `ListJourneyScreen`), reads the
/// screen after every step the way VoiceOver reads it (`GallerySameScreenReader`), and writes the reading as core's
/// JSON, `list.apple.json`, attached to the test's result (and written to `OURO_SAME_SCREEN_DIR` when it is set).
/// Decision: `docs/decisions/2026-12-14-same-screen.md`.
extension ComponentClaimTests {
    /// The core releases the same-screen files are at (core-provenance.json), when they aren't all at one. With no record to read,
    /// or a file it leaves out, there is nothing to wait for and the test runs.
    static func sameScreenFilesApart() -> String? {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let record = (try? Data(contentsOf: root.appending(path: "core-provenance.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let tree = record?["tree"] as? [String: Any], files = tree?["files"] as? [String: [String: Any]] ?? [:]
        let journeys = "Sources/OuroHXTesting/Resources/Journeys/"
        let at = ["Tests/OuroHXTests/Specs/same-screen.cases.json", journeys + "list.journey.json", journeys + "list.web.json"].compactMap { path in
            files[path].flatMap { $0["coreTag"] as? String ?? tree?["coreTag"] as? String }.map { (path: path, tag: $0) }
        }
        return Set(at.map(\.tag)).count < 2 ? nil : at.map { "\($0.path) is at core \($0.tag)" }.joined(separator: ", ")
    }

    /// Runs core's list journey and reads the screen after each step: the reading is one core's `readingProblems`
    /// accepts, every node lies inside the journey's 390 × 600 screen, and the open screen reads as Apple's kit draws
    /// it. Each difference from web's reading (core's `journeys/list.web.json`, vendored beside the journey) that the
    /// journey's `platforms.apple` doesn't allow fails, in core's words. Then, by
    /// pointer, New recipe adds Untitled recipe at the end of the list, as the journey's add step says.
    ///
    /// On iOS, without Full Keyboard Access, Tab moves only between text inputs, and this screen has none: no button
    /// takes keyboard focus, so Enter presses nothing and the reading shows no focus (iPhone 17 Pro, iOS 26.5 simulator).
    /// The decision record says why the reading keeps that rather than pressing New recipe some other way.
    ///
    /// It waits while the same-screen cases, which `OuroSameScreen` passes, and the journey's files are at different core releases.
    func testTheListJourneyIsReadAfterEveryStep() throws {
        if let apart = Self.sameScreenFilesApart() { throw XCTSkip("The list journey waits: \(apart).") }
        let file = try OuroSameScreen.journeyFile(named: "list")
        XCTAssertEqual(OuroSameScreen.journeyProblems(file), [], "core's list journey, as vendored")
        let journey = try OuroSameScreen.Journey(json: file)
        let app = launch("colors", open: false, extra: ["-journey", journey.name])
        let window = app.windows.firstMatch.frame
        if window.width < journey.screen.width || window.height < journey.screen.height {
            throw XCTSkip("The list journey lays its screen out at \(journey.screen.width) × \(journey.screen.height) points; this window is \(window.width) × \(window.height).")
        }
        let screen = try GallerySameScreenReader.frame(app)
        XCTAssertEqual(screen.width, journey.screen.width, accuracy: 0.01, "the journey's screen is not the journey's width")
        XCTAssertEqual(screen.height, journey.screen.height, accuracy: 0.01, "the journey's screen is not the journey's height")
        let reader = try GallerySameScreenReader(origin: screen.origin)

        var steps = OuroSameScreen.Steps()
        var last: [OuroSameScreen.Node] = []
        for step in journey.steps {
            if let key = step.key { try Self.press(journeyKey: key, in: app) }
            if let press = step.press {
                if let node = last.first(where: { (press.role ?? $0.role) == $0.role && (press.name ?? $0.name) == $0.name }) {
                    reader.tap(node, in: app)
                } else {
                    XCTFail("step \"\(step.id)\" presses \(press.role ?? "a node") \"\(press.name ?? "")\", which the screen didn't hold before it")
                }
            }
            last = try reader.settled(app)
            steps[step.id] = last
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(journey.name): \(step.id)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        let reading = OuroSameScreen.Reading(journey: journey.name, version: journey.version, platform: "apple",
                                             screen: .init(width: screen.width, height: screen.height), steps: steps)
        try write(reading)

        XCTAssertEqual(OuroSameScreen.readingProblems(journey, reading.json), [], "Apple's reading of the \(journey.name) journey")
        for id in steps.ids {
            for node in steps[id] ?? [] where !Self.holds(screen.size, node.box) {
                XCTFail("step \"\(id)\": the \(node.role) \"\(node.name)\" lies outside the journey's \(screen.width) × \(screen.height) screen, \(node.box.width) × \(node.box.height) at (\(node.box.x), \(node.box.y))")
            }
        }
        // The journey's page header, its button, and its item group with each recipe, each row one button: Apple reads
        // a group's label as a heading before the group, and a row's description as its button's value.
        XCTAssertEqual(steps["open"]?.map { "\($0.role) \($0.name)" }, [
            "heading Recipes", "button New recipe", "heading This week", "group This week",
            "button Braised short ribs", "button Lemon orzo", "button Miso soup",
        ], "the open screen doesn't read as the gallery draws core's list journey")
        // The journey's allowances let these nodes' boxes, values and focused states differ from web's, so what each must
        // be on Apple is held here: New recipe beside the title, ending at the 16-point margin, and each row its
        // description, the full width between the margins, at least 44 points tall, a divided row's 69 points under the last.
        let near = OuroSameScreen.boxTolerance
        for step in steps.ids {
            func find(_ role: String, _ name: String) throws -> OuroSameScreen.Node {
                try XCTUnwrap(steps[step]?.first { $0.role == role && $0.name == name }, "\(step) has no \(role) \(name)")
            }
            let title = try find("heading", "Recipes").box, new = try find("button", "New recipe").box
            XCTAssertGreaterThanOrEqual(new.height, 43.99, "New recipe's height at \(step)")
            XCTAssertEqual(new.x + new.width, journey.screen.width - 16, accuracy: near, "New recipe's right edge at \(step)")
            XCTAssertTrue(new.x >= title.x + title.width && new.y <= title.y && new.y + new.height >= title.y + title.height,
                          "New recipe isn't beside the title at \(step): \(new), title \(title)")

            XCTAssertEqual(steps[step]?.filter { $0.name == "This week" }.map(\.role), ["heading", "group"], "the list's label at \(step)")
            let label = try find("heading", "This week").box
            var top = try find("group", "This week").box.y
            XCTAssertEqual(label.y, new.y + new.height + 24, accuracy: near, "the list's label's top at \(step)")
            XCTAssertEqual(top, label.y + label.height + 8, accuracy: near, "the list's top at \(step)")
            top += 12
            for (row, words) in [("Braised short ribs", "3 hours"), ("Lemon orzo", "25 minutes"), ("Miso soup", "15 minutes")] {
                let node = try find("button", row)
                XCTAssertEqual(node.value, words, "\(row)'s row doesn't read its description at \(step)")
                XCTAssertEqual((node.states ?? []).filter { $0 != "focused" }, [], "\(row)'s row at \(step)")
                XCTAssertEqual(node.box.x, 16, accuracy: near, "\(row)'s left edge at \(step)")
                XCTAssertEqual(node.box.width, journey.screen.width - 32, accuracy: near, "\(row)'s width at \(step)")
                XCTAssertGreaterThanOrEqual(node.box.height, 43.99, "\(row)'s height at \(step)")
                XCTAssertEqual(node.box.y, top, accuracy: near, "\(row)'s top at \(step)")
                top = node.box.y + 69
            }
        }

        let web = try XCTUnwrap(OuroSameScreen.webReadingFile(named: journey.name), "\(journey.name).web.json is missing, so nothing was compared. Fix: vendor it from ouro-ui-core's standard/hx/journeys.")
        XCTAssertEqual(OuroSameScreen.readingProblems(journey, web), [], "web's reading of the \(journey.name) journey, as vendored")
        let problems = OuroSameScreen.sameScreenProblems(web: try OuroSameScreen.Reading(json: web), native: reading,
                                                         allow: journey.platforms["apple"] ?? .none)
        for problem in problems { XCTFail(problem) }

        // The add step, by pointer: New recipe adds Untitled recipe at the end of the list.
        let before = try reader.settled(app)
        app.buttons["New recipe"].tap()
        let after = try reader.settled(app)
        XCTAssertEqual(after.map(\.name), before.map(\.name) + ["Untitled recipe"], "New recipe did not add Untitled recipe at the end of the list")
    }

    /// Presses one of core's journey keys (`OuroSameScreen.keys`) where focus is, as a hardware keyboard does. Escape
    /// is pressed as Command-period (`pressEscape`).
    static func press(journeyKey key: String, in app: XCUIApplication) throws {
        let keys: [String: (XCUIKeyboardKey, XCUIElement.KeyModifierFlags)] = [
            "Tab": (.tab, []), "Shift+Tab": (.tab, .shift), "Enter": (.return, []), "Space": (.space, []),
            "ArrowUp": (.upArrow, []), "ArrowDown": (.downArrow, []), "ArrowLeft": (.leftArrow, []), "ArrowRight": (.rightArrow, []),
        ]
        if key == "Escape" { return pressEscape(app) }
        guard let (pressed, modifiers) = keys[key] else {
            throw GalleryTreeReader.Unreadable(description: "the journey presses \"\(key)\", which isn't one of core's keys. Fix: one of \(OuroSameScreen.keys.joined(separator: ", ")).")
        }
        app.typeKey(pressed, modifierFlags: modifiers)
    }

    /// Whether a screen of `size` holds `box`, with a hundredth of a point for rounding.
    static func holds(_ size: CGSize, _ box: OuroSameScreen.Box) -> Bool {
        box.x >= -0.01 && box.y >= -0.01 && box.x + box.width <= size.width + 0.01 && box.y + box.height <= size.height + 0.01
    }

    /// Attaches `reading` to the test's result as `<journey>.apple.json`, and writes it to `OURO_SAME_SCREEN_DIR` when
    /// that is set, as core's command reads it.
    private func write(_ reading: OuroSameScreen.Reading) throws {
        let data = Data((reading.json.text(indent: 2) + "\n").utf8)
        let name = "\(reading.journey).\(reading.platform).json"
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["OURO_SAME_SCREEN_DIR"], !dir.isEmpty {
            try data.write(to: URL(fileURLWithPath: dir).appending(path: name))
        }
    }
}

/// Reads the screen as core's same-screen rule reads a native kit's ("Readings" in `standard/hx/same-screen.md`): the
/// nodes VoiceOver reads, flat, in its order, containers before what they hold. Each is one of core's roles
/// (`OuroSameScreen.roles`), its name, its states, its value, its place in the focus order and its box, in points from
/// the journey screen's top-left corner.
///
/// It reads what `GalleryTreeReader` reads for the same-tree rule, from one snapshot: an accessibility element is a node,
/// and what is inside one isn't, since VoiceOver never moves into an element; a container VoiceOver doesn't stop on is a
/// `group` when it has a label, and otherwise only holds what it holds. The gallery's own chrome (`gallery.` identifiers,
/// such as the journey's frame), the keyboard and the scroll bars are left out. A node's role comes from its XCUITest
/// element type and, for text and the containers SwiftUI reports as "other", its traits: the header trait makes a
/// heading. Its states are `disabled` (not enabled), `selected`, `focused` (XCUITest's focus, or the keyboard focus it
/// reports as `hasKeyboardFocus`) and, for a switch or a checkbox, `checked`; iOS reports none of `busy`, `expanded` or
/// `invalid` for these components. On iOS, without Full Keyboard Access, Tab stops only at enabled text inputs, in the
/// order VoiceOver reads them (`testTabAndShiftTabWalkTheFieldsInReadingOrder`), so only they have a place in the focus
/// order.
@MainActor
struct GallerySameScreenReader {
    let tree: GalleryTreeReader
    /// Where the journey's screen starts, in XCUITest's points: each box is measured from it.
    let origin: CGPoint

    init(origin: CGPoint) throws {
        tree = try GalleryTreeReader()
        self.origin = origin
    }

    /// Where the journey's screen is, as the gallery reports it (`gallery.journey.frame`: "0.0 62.0 390.0 600.0").
    static func frame(_ app: XCUIApplication) throws -> CGRect {
        let probe = app.staticTexts["gallery.journey.frame"]
        guard probe.waitForExistence(timeout: 10) else {
            throw GalleryTreeReader.Unreadable(description: "the gallery shows no journey frame (gallery.journey.frame). Fix: launch it with -journey and a journey's name.")
        }
        let numbers = probe.label.split(separator: " ").compactMap { Double($0) }
        guard numbers.count == 4 else {
            throw GalleryTreeReader.Unreadable(description: "the journey frame reads \"\(probe.label)\", not its x, y, width and height")
        }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    /// The screen's nodes once it holds still: read until two readings 0.3 s apart agree, for at most `timeout` seconds,
    /// as `GalleryTreeReader` reads a page. When none agree, the last reading stands.
    func settled(_ app: XCUIApplication, timeout: TimeInterval = 5) throws -> [OuroSameScreen.Node] {
        let deadline = Date().addingTimeInterval(timeout)
        var last = try nodes(app.snapshot())
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.3)
            let now = try nodes(app.snapshot())
            if now == last { return now }
            last = now
        }
        print("[ouro-hx] same screen: the screen never read the same twice in \(Int(timeout)) s; its last reading stands")
        return last
    }

    /// The nodes in one snapshot, in the order VoiceOver reads them.
    func nodes(_ snapshot: XCUIElementSnapshot) throws -> [OuroSameScreen.Node] {
        var nodes: [OuroSameScreen.Node] = []
        try walk(snapshot, into: &nodes)
        var focus = 0
        for i in nodes.indices where nodes[i].role == "textbox" && !(nodes[i].states ?? []).contains("disabled") {
            focus += 1
            nodes[i].focus = focus
        }
        return nodes
    }

    /// Presses `node` with a pointer, at the middle of its box.
    func tap(_ node: OuroSameScreen.Node, in app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: origin.x + node.box.x + node.box.width / 2, dy: origin.y + node.box.y + node.box.height / 2))
            .tap()
    }

    private func walk(_ e: XCUIElementSnapshot, into nodes: inout [OuroSameScreen.Node]) throws {
        if GalleryTreeReader.leftOut(e) { return }
        if e.elementType != .application && e.elementType != .window {
            let (isElement, traits) = try tree.element(e)
            if isElement {
                guard let role = Self.role(e.elementType, traits) else {
                    throw GalleryTreeReader.Unreadable(description: "\"\(e.label)\" is XCUITest's \(GalleryTreeReader.role(e.elementType)), which has no role in core's same-screen rule. Fix: map it to one of \(OuroSameScreen.roles.joined(separator: ", ")) in GallerySameScreenReader.role.")
                }
                nodes.append(node(e, role: role))
                return
            }
            if !e.label.isEmpty && !e.children.isEmpty { nodes.append(node(e, role: "group")) }
        }
        for child in e.children { try walk(child, into: &nodes) }
    }

    private func node(_ e: XCUIElementSnapshot, role: String) -> OuroSameScreen.Node {
        var states: Set<String> = []
        var value = GalleryTreeReader.text(e.value)
        if role != "group" {
            if !e.isEnabled { states.insert("disabled") }
            if e.isSelected { states.insert("selected") }
            let object = e as AnyObject
            let keyboard = object.responds(to: NSSelectorFromString("hasKeyboardFocus")) && (object.value(forKey: "hasKeyboardFocus") as? Bool) == true
            if e.hasFocus || keyboard { states.insert("focused") }
        }
        switch role {
        case "checkbox":
            if value == "1" { states.insert("checked") }
            value = nil
        case "textbox":
            // An empty text input reports its placeholder as its value.
            if value == GalleryTreeReader.text(e.placeholderValue) { value = nil }
        case "group":
            value = nil
        default:
            break
        }
        let box = OuroSameScreen.Box(x: e.frame.minX - origin.x, y: e.frame.minY - origin.y, width: e.frame.width, height: e.frame.height)
        let listed = OuroSameScreen.states.filter(states.contains)
        return OuroSameScreen.Node(role: role, name: e.label, states: listed.isEmpty ? nil : listed, value: value, box: box)
    }

    /// Core's role for an accessibility element of XCUITest's `type` with `traits`, or nil when core has none for it.
    static func role(_ type: XCUIElement.ElementType, _ traits: UIAccessibilityTraits) -> String? {
        switch type {
        case .button: "button"
        case .staticText: traits.contains(.header) ? "heading" : "text"
        case .image: "image"
        case .textField, .secureTextField, .textView, .searchField: "textbox"
        case .progressIndicator, .activityIndicator: "progressbar"
        case .checkBox, .switch, .toggle: "checkbox"
        case .cell: "listitem"
        case .other:
            if traits.contains(.header) { "heading" } else if traits.contains(.button) { "button" } else if traits.contains(.image) { "image" } else { "text" }
        default: nil
        }
    }
}
