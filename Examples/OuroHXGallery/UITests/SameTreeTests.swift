import OuroHX
import OuroHXTesting
import UIKit
import XCTest

extension ComponentClaimTests {
    /// Claim theme.same-tree (ouro-ui-core's `standard/hx/same-tree.md`): a theme changes how a component looks, never
    /// what it is. Every component page, launched once, is switched through core's 14 settings (`GallerySetting`), and
    /// the tree VoiceOver reads under each (`GalleryTreeReader`) is compared with Pearl in light's by the port of core's
    /// comparison (`OuroSameTree`). A theme, a colour scheme or Increase Contrast that renames, hides, adds or reorders
    /// a node, changes its traits, value or custom actions, or moves it in the focus order, fails with core's sentence.
    func testEveryPageReadsTheSameTreeInEveryTheme() throws {
        XCTAssertEqual(GallerySetting.all.map(\.name), OuroSameTree.settings, "The gallery's settings are not core's SAME_TREE_SETTINGS, in order")
        // `OURO_SAME_TREE_PAGES=toasts,sheet` (as `TEST_RUNNER_OURO_SAME_TREE_PAGES` to xcodebuild) reads only those pages.
        let only = ProcessInfo.processInfo.environment["OURO_SAME_TREE_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        let reader = try GalleryTreeReader()
        var read = 0, actions = 0
        for claims in GalleryPageClaims.all where only?.contains(claims.page) ?? true {
            let started = Date()
            let app = launch(claims.page, extra: ["-settings", "1"])
            var readings: OuroSameTree.Readings = [:]
            for setting in GallerySetting.all {
                readings[setting.name] = try reader.read(app, under: setting)
            }
            let problems = OuroSameTree.sameTreeProblems(readings)
            if !problems.isEmpty {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let attachment = XCTAttachment(data: try encoder.encode(readings), uniformTypeIdentifier: "public.json")
                attachment.name = "\(claims.page) readings by setting"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            for problem in problems { XCTFail("\(claims.page): \(problem)") }
            let base = readings[OuroSameTree.base] ?? []
            let nodes = GalleryTreeReader.count(base)
            let stops = GalleryTreeReader.count(base) { $0.focus != nil }
            let acting = GalleryTreeReader.count(base) { $0.actions != nil }
            print("[ouro-hx] same tree: \(claims.page), \(nodes) nodes (\(stops) VoiceOver stops, \(acting) with custom actions) under each of \(readings.count) settings, \(problems.count) problems, \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
            // A reading with no node, or none VoiceOver moves to, would pass with nothing compared: every page has both.
            XCTAssertGreaterThan(nodes, 0, "\(claims.page): nothing was read under \(OuroSameTree.base)")
            XCTAssertGreaterThan(stops, 0, "\(claims.page): no node VoiceOver moves to was read under \(OuroSameTree.base). Fix: find where this Xcode says which nodes are accessibility elements (XC_kAXXCAttributeIsElement), and read it there.")
            app.terminate()
            read += 1
            actions += acting
        }
        XCTAssertGreaterThan(read, 0, "no page was read")
        // The toast stack offers Show all as a custom action (OuroToast), so a run of every page reads at least one.
        if only == nil {
            XCTAssertGreaterThan(actions, 0, "no page's reading held a custom action, though the toasts page's stack offers Show all. Fix: find where this Xcode reads an element's custom actions (XC_kAXXCAttributeCustomActions), and read them there.")
        }
    }
}

/// Reads the tree VoiceOver reads from one snapshot of the gallery, in XCUITest's words: each node's element type as its
/// role, its label as its name, its traits (as UIKit names them), value and placeholder as its states, its custom
/// actions in order, and, for each node VoiceOver moves to, its place in the order the tree lists them as its focus:
/// an accessibility element counts, and what is inside one doesn't, since VoiceOver never moves into an element (a
/// button's own words are read as the button). The gallery's own chrome (identifiers starting `gallery.`, such as its
/// header, which names the setting), the keyboard and the system's scroll bars (whose value is how far the page is
/// scrolled) are left out: none is a component's.
///
/// Custom actions and whether a node is one VoiceOver moves to come from XCUITest's accessibility client, which has no
/// public API for them: `XC_kAXXCAttributeCustomActions` and `XC_kAXXCAttributeIsElement`, the attributes
/// WebDriverAgent reads for Appium's `customActions`. When XCUITest no longer offers its client, the reader throws; when
/// it stops reporting either attribute, the test fails, because every page has a node VoiceOver moves to and the toasts
/// page has a custom action.
@MainActor
struct GalleryTreeReader {
    private typealias Attributes = @convention(c) (AnyObject, Selector, AnyObject, NSArray, UnsafeMutablePointer<NSError?>?) -> NSDictionary?
    private static let actionsAttribute = "XC_kAXXCAttributeCustomActions"
    private static let elementAttribute = "XC_kAXXCAttributeIsElement"
    private let client: NSObject
    private let attributes: Attributes
    private let selector = NSSelectorFromString("attributesForElement:attributes:error:")

    struct Unreadable: Error, CustomStringConvertible {
        let description: String
    }

    init() throws {
        guard let client = (XCUIDevice.shared as NSObject).value(forKey: "accessibilityInterface") as? NSObject,
              let implementation = client.method(for: selector) else {
            throw Unreadable(description: "XCUITest's accessibility client (XCUIDevice.accessibilityInterface, attributesForElement:attributes:error:) is gone. Fix: find where this Xcode reads an element's custom actions, and read them there.")
        }
        self.client = client
        attributes = unsafeBitCast(implementation, to: Attributes.self)
    }

    /// Switches the gallery to `setting` and waits until every `GallerySettingMarker` on screen shows it (the theme, the
    /// scheme and the contrast, as the page and any sheet over it read them from their environment), then reads the
    /// tree until two readings 0.3 s apart agree. Nil, a missing reading, when the gallery never showed the setting in
    /// `timeout` seconds.
    func read(_ app: XCUIApplication, under setting: GallerySetting, timeout: TimeInterval = 10) throws -> [OuroSameTree.Node]? {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(setting.notification as CFString), nil, nil, true)
        let deadline = Date().addingTimeInterval(timeout)
        var last: [OuroSameTree.Node]?
        while Date() < deadline {
            let snapshot = try app.snapshot()
            if Self.shows(setting, snapshot) {
                let now = try nodes(snapshot)
                if now == last { return now }
                last = now
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        if last != nil { print("[ouro-hx] same tree: \(setting.name) never read the same twice in \(Int(timeout)) s; its last reading stands") }
        return last
    }

    /// Whether the gallery shows `setting`: there is a `GallerySettingMarker`, and every one names `setting`.
    static func shows(_ setting: GallerySetting, _ snapshot: XCUIElementSnapshot) -> Bool {
        let drawn = markers(in: snapshot)
        return !drawn.isEmpty && drawn.allSatisfy { $0 == setting.name }
    }

    private static func markers(in e: XCUIElementSnapshot) -> [String] {
        (e.identifier == "gallery.drawn" ? [e.label] : []) + e.children.flatMap { markers(in: $0) }
    }

    /// The nodes under the application: its windows, each with what they hold.
    func nodes(_ snapshot: XCUIElementSnapshot) throws -> [OuroSameTree.Node] {
        var focus = 0
        return try snapshot.children.compactMap { try node($0, focus: &focus, inElement: false) }
    }

    private func node(_ e: XCUIElementSnapshot, focus: inout Int, inElement: Bool) throws -> OuroSameTree.Node? {
        if Self.leftOut(e) { return nil }
        guard let object = e as? NSObject, let traits = object.value(forKey: "traits") as? NSNumber,
              let element = object.value(forKey: "accessibilityElement") as AnyObject? else {
            throw Unreadable(description: "an XCUIElementSnapshot no longer has its traits or its accessibility element. Fix: read them where this Xcode keeps them.")
        }
        var error: NSError?
        guard let read = attributes(client, selector, element, [Self.actionsAttribute, Self.elementAttribute] as NSArray, &error) else {
            throw Unreadable(description: "XCUITest's accessibility client read nothing for \(e.elementType.rawValue) \"\(e.label)\": \(String(describing: error))")
        }
        var node = OuroSameTree.Node(role: Self.role(e.elementType), name: e.label)
        var states = Self.traitNames(UIAccessibilityTraits(rawValue: traits.uint64Value))
        if !e.isEnabled { states.append("notEnabled") }
        if e.isSelected { states.append("selected") }
        if let value = Self.text(e.value) { states.append("value: \(value)") }
        if let placeholder = Self.text(e.placeholderValue) { states.append("placeholder: \(placeholder)") }
        // UIKit's selected and not-enabled traits say again what isSelected and isEnabled say: each is one state.
        var seen = Set<String>()
        states = states.filter { seen.insert($0).inserted }
        node.states = states.isEmpty ? nil : states
        let actions = (read[Self.actionsAttribute] as? [NSDictionary] ?? []).compactMap { $0["CustomActionName"] as? String }
        node.actions = actions.isEmpty ? nil : actions
        let isElement = (read[Self.elementAttribute] as? NSNumber)?.boolValue == true
        if isElement && !inElement {
            focus += 1
            node.focus = focus
        }
        let children = try e.children.compactMap { try self.node($0, focus: &focus, inElement: inElement || isElement) }
        node.children = children.isEmpty ? nil : children
        return node
    }

    /// Whether VoiceOver moves to `e`, an accessibility element (`XC_kAXXCAttributeIsElement`), and its traits: what
    /// the same-screen reading (`GallerySameScreenReader`) needs of a node beyond XCUITest's public API.
    func element(_ e: XCUIElementSnapshot) throws -> (isElement: Bool, traits: UIAccessibilityTraits) {
        guard let object = e as? NSObject, let traits = object.value(forKey: "traits") as? NSNumber,
              let element = object.value(forKey: "accessibilityElement") as AnyObject? else {
            throw Unreadable(description: "an XCUIElementSnapshot no longer has its traits or its accessibility element. Fix: read them where this Xcode keeps them.")
        }
        var error: NSError?
        guard let read = attributes(client, selector, element, [Self.elementAttribute] as NSArray, &error) else {
            throw Unreadable(description: "XCUITest's accessibility client read nothing for \(e.elementType.rawValue) \"\(e.label)\": \(String(describing: error))")
        }
        return ((read[Self.elementAttribute] as? NSNumber)?.boolValue == true, UIAccessibilityTraits(rawValue: traits.uint64Value))
    }

    /// The gallery's own chrome, a keyboard, and the system's scroll bars: not a component's.
    static func leftOut(_ e: XCUIElementSnapshot) -> Bool {
        e.identifier.hasPrefix("gallery.") || e.elementType == .keyboard
            || e.label.hasPrefix("Vertical scroll bar") || e.label.hasPrefix("Horizontal scroll bar")
    }

    /// How many of `nodes` and their descendants `counts`.
    static func count(_ nodes: [OuroSameTree.Node], where counts: (OuroSameTree.Node) -> Bool = { _ in true }) -> Int {
        nodes.reduce(0) { $0 + (counts($1) ? 1 : 0) + count($1.children ?? [], where: counts) }
    }

    /// A value or placeholder as words, or nil when there is none.
    static func text(_ value: Any?) -> String? {
        switch value {
        case let string as String: string.isEmpty ? nil : string
        case let number as NSNumber: number.stringValue
        default: nil
        }
    }

    /// UIKit's public traits, by their names in UIKit; private bits are left out.
    static func traitNames(_ traits: UIAccessibilityTraits) -> [String] {
        let named: [(UIAccessibilityTraits, String)] = [
            (.button, "button"), (.link, "link"), (.image, "image"), (.selected, "selected"), (.playsSound, "playsSound"),
            (.keyboardKey, "keyboardKey"), (.staticText, "staticText"), (.summaryElement, "summaryElement"),
            (.notEnabled, "notEnabled"), (.updatesFrequently, "updatesFrequently"), (.searchField, "searchField"),
            (.startsMediaSession, "startsMediaSession"), (.adjustable, "adjustable"),
            (.allowsDirectInteraction, "allowsDirectInteraction"), (.causesPageTurn, "causesPageTurn"), (.tabBar, "tabBar"),
            (.header, "header"), (.toggleButton, "toggleButton"), (.supportsZoom, "supportsZoom"),
        ]
        return named.filter { traits.contains($0.0) }.map(\.1)
    }

    /// XCUITest's name for an element type.
    static func role(_ type: XCUIElement.ElementType) -> String {
        let names: [XCUIElement.ElementType: String] = [
            .any: "any", .other: "other", .application: "application", .group: "group", .window: "window", .sheet: "sheet",
            .alert: "alert", .dialog: "dialog", .button: "button", .radioButton: "radioButton", .radioGroup: "radioGroup",
            .checkBox: "checkBox", .popUpButton: "popUpButton", .comboBox: "comboBox", .menuButton: "menuButton",
            .toolbarButton: "toolbarButton", .popover: "popover", .keyboard: "keyboard", .key: "key",
            .navigationBar: "navigationBar", .tabBar: "tabBar", .tabGroup: "tabGroup", .toolbar: "toolbar",
            .statusBar: "statusBar", .table: "table", .tableRow: "tableRow", .tableColumn: "tableColumn",
            .outline: "outline", .outlineRow: "outlineRow", .collectionView: "collectionView", .slider: "slider",
            .pageIndicator: "pageIndicator", .progressIndicator: "progressIndicator",
            .activityIndicator: "activityIndicator", .segmentedControl: "segmentedControl", .picker: "picker",
            .pickerWheel: "pickerWheel", .switch: "switch", .toggle: "toggle", .link: "link", .image: "image",
            .icon: "icon", .searchField: "searchField", .scrollView: "scrollView", .scrollBar: "scrollBar",
            .staticText: "staticText", .textField: "textField", .secureTextField: "secureTextField",
            .datePicker: "datePicker", .textView: "textView", .menu: "menu", .menuItem: "menuItem", .map: "map",
            .webView: "webView", .stepper: "stepper", .tab: "tab", .cell: "cell", .grid: "grid",
            .layoutArea: "layoutArea", .layoutItem: "layoutItem", .handle: "handle",
        ]
        return names[type] ?? "elementType \(type.rawValue)"
    }
}
