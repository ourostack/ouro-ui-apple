import Foundation
import OuroHX

// Ported from core's src/screen.mts, a preview: it can change without notice until an app has shipped with it on iPhone,
// Android and the web. Core's cases, vendored in Tests/OuroA2UITests/Screen/screens.cases.json, prove it finds the same
// problems in the same words.

/// One field an event sends with it. Core's `ScreenEventField`.
struct OuroScreenField: Sendable {
    let name: String
    /// string, strings, boolean or number.
    let type: String
    /// Its text names something on the screen now: "children" for the ids of the part's own children, or one of the
    /// part's `strings` props.
    let names: String?
    /// Every one of them exactly once, as a new order is.
    let all: Bool
}

/// What a screen may hold of one kind of part, and what it tells the app a person did. Core's `ScreenPart`.
struct OuroScreenPart: Sendable {
    let spec: A2UIComponentSpec
    let events: [(name: String, fields: [OuroScreenField])]
    let namedBy: String?
    let covers: Bool
    let exact: Bool
    /// The props that say which of its children go in a place of their own, by id. The rest are its content.
    let slots: [String]
    /// Which of its slots only show things. Nothing a person can use goes in one.
    let showsOnly: [String]
    /// The props that are a colour of the app's own, as `#rrggbb`.
    let colors: [String]
    /// The props that are only spoken, beside its name.
    let alsoSpoken: [String]

    init(_ spec: A2UIComponentSpec, events: [(name: String, fields: [OuroScreenField])] = [], namedBy: String? = nil, covers: Bool = false, exact: Bool = false,
         slots: [String] = [], showsOnly: [String] = [], colors: [String] = [], alsoSpoken: [String] = []) {
        self.spec = spec
        self.events = events
        self.namedBy = namedBy
        self.covers = covers
        self.exact = exact
        self.slots = slots
        self.showsOnly = showsOnly
        self.colors = colors
        self.alsoSpoken = alsoSpoken
    }

    func event(_ name: String) -> [OuroScreenField]? { events.first { bytes($0.name) == bytes(name) }?.fields }

    /// Whether an event is what a person typed: a `change` that sends the number of its edit. Core's `isTyping`.
    func isTyping(_ name: String) -> Bool { name == "change" && event(name)?.contains { $0.name == "edit" } == true }
}

/// Two strings are one id only when their code units are the same, as core compares them; Swift's `==` also takes "é"
/// and "e\u{301}" as one.
func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

/// Every problem that keeps an app's own parts out of its screens.
public struct OuroScreenCatalogError: Error, Sendable, Equatable, CustomStringConvertible {
    public let problems: [String]
    public var description: String { problems.joined(separator: " ") }
}

/// Preview: what an app's own screen may hold. That is Ouro HX's components that only show things, Ouro's screen parts
/// (`Screen.Button`, `Screen.TextField`, `Screen.Item` and `Screen.Page`) and the app's own parts, named `App.` and then a capital letter.
///
/// It isn't an ``A2UICatalog``, so nothing that takes an agent's catalog takes it: a card could otherwise pretend to be
/// the app. Core's `screenCatalog`.
public struct OuroScreenCatalog: Sendable, Equatable {
    /// 0 while this is a preview. Core's `SCREEN_VERSION`.
    public static let version = 0

    let components: [(String, OuroScreenPart)]
    /// The same components without their events, for the check a card's tree gets too. No agent's catalog can be made
    /// this way (``A2UICatalog/init(json:)``).
    let shown: A2UICatalog
    /// The app's own parts, as given.
    private let parts: A2UIJSON

    /// The catalog without parts of your own.
    public init() { self.init(checked: A2UIObject()) }

    /// `parts` is core's object of `{ "App.Name": { description, props, events, namedBy, covers, exact, slots, showsOnly } }`, the same one
    /// Android and the web are given. Throws ``OuroScreenCatalogError`` with every problem when a part is wrong.
    public init(parts: A2UIJSON) throws(OuroScreenCatalogError) {
        let problems = Self.partProblems(parts)
        guard problems.isEmpty, let parts = parts.object else { throw OuroScreenCatalogError(problems: problems) }
        self.init(checked: parts)
    }

    private init(checked parts: A2UIObject) {
        components = A2UI.components.filter { !A2UI.inputComponents.contains($0.0) }.map { ($0.0, OuroScreenPart($0.1)) }
            + Self.screenParts + parts.pairs.map { ($0, OuroScreenPart(checked: $1)) }
        shown = A2UICatalog(screen: components.map { ($0.0, $0.1.spec) })
        self.parts = .object(parts)
    }

    public static func == (a: OuroScreenCatalog, b: OuroScreenCatalog) -> Bool { a.parts == b.parts }

    func part(_ name: String) -> OuroScreenPart? { components.first { bytes($0.0) == bytes(name) }?.1 }

    /// Ouro's own screen parts, in core's order. One joins when web, Apple and Android all draw it. Core's
    /// `SCREEN_COMPONENTS`.
    static let screenParts: [(String, OuroScreenPart)] = [
        ("Screen.Button", OuroScreenPart(A2UIComponentSpec(description: "A control a person presses to do one thing, such as Add to list or Send.", props: [
            A2UIProp(name: "label", description: "The words on it, which are also its spoken name.", required: true, kind: .string),
            A2UIProp(name: "tone", description: "The colour role, from the theme.", required: false, kind: .enumeration(values: ["primary", "secondary", "destructive", "success", "warning"], default: "primary")),
            A2UIProp(name: "variant", description: "Visual weight: solid fills with the tone, soft tints, outline draws the edge, plain draws text only.", required: false, kind: .enumeration(values: ["solid", "soft", "outline", "plain"], default: "solid")),
            A2UIProp(name: "size", description: "Height. Every size keeps a 44-point target on touch.", required: false, kind: .enumeration(values: ["sm", "md", "lg"], default: "md")),
            A2UIProp(name: "disabled", description: "Can't be pressed, and says so to assistive technology.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "busy", description: "What it started is still running: it keeps its width and can't be pressed again.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "exact", description: "A press counts only if the button hasn't changed since the person pressed it, such as Delete 3 photos.", required: false, kind: .boolean(default: false)),
        ]), events: [("press", [])], namedBy: "label")),
        ("Screen.TextField", OuroScreenPart(A2UIComponentSpec(description: "A labelled field for a line of text a person types, such as an email address. The kit shows what they type at once and numbers each edit, so typing never waits for a tree and nothing typed is lost.", props: [
            A2UIProp(name: "label", description: "What the field is for, shown above it and its spoken name. A placeholder is never the name.", required: true, kind: .string),
            A2UIProp(name: "text", description: "The text in the field. A field that has just appeared takes it. After that, it takes it only when edit is the number of the person's latest edit, and never while a word is half composed, so an answer to older typing never overwrites newer.", required: false, kind: .string),
            A2UIProp(name: "edit", description: "The number of the edit that text answers, as text, such as 4: the one its last change sent. A field that has just appeared counts on from it, so its next edit is 5. Left out, it is 0, before anything was typed.", required: false, kind: .string),
            A2UIProp(name: "placeholder", description: "An example of what to type, shown while the field is empty.", required: false, kind: .string),
            A2UIProp(name: "description", description: "Supporting words under the label, read after the name.", required: false, kind: .string),
            A2UIProp(name: "error", description: "What is wrong. The field is invalid while it has one, and its edge turns destructive.", required: false, kind: .string),
            A2UIProp(name: "type", description: "What kind of text it holds; each sets the keyboard and autofill. It never refuses what a person types, so an email field can take a phone number: only error marks it wrong. password adds a show button.", required: false, kind: .enumeration(values: ["text", "email", "password", "tel", "url", "search"], default: "text")),
            A2UIProp(name: "variant", description: "outline draws the box; plain draws none, for a field in a frame the app draws.", required: false, kind: .enumeration(values: ["outline", "plain"], default: "outline")),
            A2UIProp(name: "size", description: "md is 44 points tall; lg is 56 with larger text, for a page's main search.", required: false, kind: .enumeration(values: ["md", "lg"], default: "md")),
            A2UIProp(name: "required", description: "The field must be filled; the label gets a marker and the name says required.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "hideLabel", description: "Hides the label's words; the field keeps it as its name.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "clearable", description: "Adds a Clear button while there is text.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "disabled", description: "The field and its buttons can't be used.", required: false, kind: .boolean(default: false)),
        ]), events: [("change", [OuroScreenField(name: "text", type: "string", names: nil, all: false), OuroScreenField(name: "edit", type: "number", names: nil, all: false)]), ("submit", [])], namedBy: "label")),
        ("Screen.Item", OuroScreenPart(A2UIComponentSpec(description: "A row in a list: a title, a line under it, and what goes before, after and under the words.", props: [
            A2UIProp(name: "title", description: "What the row is, such as a recipe's name.", required: true, kind: .string),
            A2UIProp(name: "description", description: "A short line under the title.", required: false, kind: .string),
            A2UIProp(name: "variant", description: "plain has no frame, for rows in a group; outline is a bordered box for a row on its own.", required: false, kind: .enumeration(values: ["plain", "outline"], default: "plain")),
            A2UIProp(name: "size", description: "Space above and below the words.", required: false, kind: .enumeration(values: ["md", "sm"], default: "md")),
            A2UIProp(name: "mediaSize", description: "icon is a muted tile for a symbol or one emoji, hidden from assistive technology; sm, md and lg are pictures.", required: false, kind: .enumeration(values: ["icon", "sm", "md", "lg"], default: "sm")),
            A2UIProp(name: "pressable", description: "Pressing the row opens something. Left out, it only shows things, and its actions can still be pressed.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "media", description: "The id of the child that goes before the words. It only shows something.", required: false, kind: .string),
            A2UIProp(name: "actions", description: "The ids of the children that go after the words, in order.", required: false, kind: .strings),
            A2UIProp(name: "children", description: "Its media, its actions and its content. The content goes under the words, in this order; where the others are in the list changes nothing.", required: false, kind: .children),
        ]), events: [("press", [])], namedBy: "title", slots: ["media", "actions"], showsOnly: ["media"])),
        ("Screen.Page", OuroScreenPart(A2UIComponentSpec(description: "A whole screen: a bar with its title, and under it what it holds, which scrolls and can be refreshed. It is the root of its tree.", props: [
            A2UIProp(name: "title", description: "The page's name, in the bar.", required: true, kind: .string),
            A2UIProp(name: "fill", description: "A colour of the app's own for the bar, such as #6b3f1d, the same in light and dark. The kit draws what is on it black or white, whichever reads better.", required: false, kind: .string),
            A2UIProp(name: "layout", description: "inset puts margins around the children and a gap between them; edge has neither, for rows that run from side to side.", required: false, kind: .enumeration(values: ["inset", "edge"], default: "inset")),
            A2UIProp(name: "refreshable", description: "A person can ask for what's new, by pulling the page down or with the platform's other ways.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "refreshing", description: "What's new is on its way, whoever asked. The page can still be used, and can't be refreshed again.", required: false, kind: .boolean(default: false)),
            A2UIProp(name: "refreshLabel", description: "The name of the button or action that refreshes, when Refresh isn't right.", required: false, kind: .string),
            A2UIProp(name: "refreshingLabel", description: "What assistive technology says while it refreshes, when Refreshing isn't right.", required: false, kind: .string),
            A2UIProp(name: "children", description: "What it holds, from the top down, laid out as in a vertical Stack. A Heading in it is level 2 or 3, because the title is level 1.", required: false, kind: .children),
        ]), events: [("refresh", [])], namedBy: "title", colors: ["fill"], alsoSpoken: ["refreshLabel", "refreshingLabel"])),
    ]
}

extension OuroScreenPart {
    /// A part that has no problems (``OuroScreenCatalog/partProblems(_:)``).
    fileprivate init(checked spec: A2UIJSON) {
        let props = (spec["props"]?.object?.pairs ?? []).map { name, prop in
            let type = prop["type"]
            let kind: A2UIPropKind = switch type?["kind"]?.string {
            case "strings": .strings
            case "children": .children
            case "terms": .terms
            case "enum": .enumeration(values: type?["values"]?.array?.compactMap(\.string) ?? [], default: type?["default"]?.string ?? "")
            case "boolean": .boolean(default: type?["default"] == .bool(true))
            case "level": .level(default: Int(type?["default"]?.number ?? 2))
            default: .string
            }
            return A2UIProp(name: name, description: prop["description"]?.string ?? "", required: isTruthy(prop["required"]), kind: kind)
        }
        self.init(A2UIComponentSpec(description: spec["description"]?.string ?? "", props: props),
                  events: (spec["events"]?.object?.pairs ?? []).map { name, event in
                      (name, (event["value"]?.object?.pairs ?? []).map { key, field in
                          OuroScreenField(name: key, type: field["type"]?.string ?? "", names: field["names"]?.string, all: field["all"] == .bool(true))
                      })
                  },
                  namedBy: spec["namedBy"]?.string, covers: spec["covers"] == .bool(true), exact: spec["exact"] == .bool(true),
                  slots: spec["slots"]?.array?.compactMap(\.string) ?? [], showsOnly: spec["showsOnly"]?.array?.compactMap(\.string) ?? [])
    }
}

/// What JavaScript takes as true, for a value core reads that way.
private func isTruthy(_ value: A2UIJSON?) -> Bool {
    switch value {
    case nil, .null: false
    case .bool(let b): b
    case .number(let n): n != 0 && !n.isNaN
    case .string(let s): !s.isEmpty
    case .array, .object: true
    }
}

// MARK: An app's own parts

extension OuroScreenCatalog {
    /// What an app says about a part of its own.
    static let partFields = ["description", "props", "events", "namedBy", "covers", "exact", "slots", "showsOnly"]

    /// Why an app's own parts can't join its screens, or an empty list when they can. Core's `screenPartProblems`.
    static func partProblems(_ parts: A2UIJSON) -> [String] {
        guard let parts = parts.object else { return ["parts is an object of { name: spec }."] }
        var problems: [String] = []
        for (name, spec) in parts.pairs {
            let at = "component \(name)"
            if !(name.hasPrefix("App.") && isWord(name.dropFirst(4), capital: true)) {
                problems.append("\(at): a screen part of your own is named App. and then a capital letter, letters and digits, such as App.Wheel.")
            }
            problems += specProblems(spec, at)
            guard let o = spec.object, let props = o["props"]?.object else { continue }
            // A misspelt `covers` or `exact` would switch a safeguard off without a word.
            func unknown(_ o: A2UIObject, _ known: [String], _ there: String) {
                for key in o.keys where !known.contains(key) { problems.append("\(there) has no \(key); it holds \(known.joined(separator: ", ")).") }
            }
            func kind(of key: String?) -> String? { key.flatMap { props[$0]?["type"]?["kind"]?.string } }
            unknown(o, partFields, at)
            for key in ["disabled", "exact"] {
                guard let prop = props[key] else { continue }
                if kind(of: key) != "boolean" || prop["type"]?["default"] != .bool(false) {
                    problems.append("\(at): prop \(key) is a boolean that is false when left out, because an event's check reads it.")
                }
            }
            for flag in ["covers", "exact"] {
                if let value = o[flag], !value.isBool { problems.append("\(at): \(flag) is true or false.") }
            }
            let named = o["namedBy"], covers = o["covers"] == .bool(true)
            if let named, kind(of: named.string) != "string" { problems.append("\(at): namedBy is one of its string props.") }
            if named == nil, covers { problems.append("\(at): it covers the screen, so namedBy says which prop a screen reader speaks.") }
            if let given = o["slots"] {
                let slots = given.array.map { $0.map(\.string) }
                let isList = slots.map { $0.allSatisfy { ["string", "strings"].contains(kind(of: $0)) } && Set($0.map { $0.map(bytes) }).count == $0.count } ?? false
                if !isList || kind(of: "children") != "children" {
                    problems.append("\(at): slots lists its string and strings props that name its children, each once, and it has a children prop.")
                }
                if let slots, let name = named?.string, slots.contains(where: { $0.map(bytes) == bytes(name) }) {
                    problems.append("\(at): \(name) can't be both a slot and namedBy, or a screen reader would speak a child's id.")
                }
            }
            if let given = o["showsOnly"] {
                let isSome = given.array.flatMap { shown in o["slots"]?.array.map { slots in shown.allSatisfy { one in slots.contains { same($0, one) } } } }
                if isSome != true { problems.append("\(at): showsOnly lists some of its slots.") }
            }
            guard let given = o["events"] else { continue }
            guard let events = given.object else {
                problems.append("\(at): events is an object of { name: { description, value? } }.")
                continue
            }
            if named == nil, !covers, !events.isEmpty { problems.append("\(at): a person can use it, so namedBy says which prop a screen reader speaks.") }
            for (event, e) in events.pairs {
                let there = "\(at): event \(event)"
                if let e = e.object { unknown(e, ["description", "value"], there) }
                if !isWord(event, digits: false) || isBuiltIn(event) {
                    problems.append("\(there) starts with a lower-case letter, holds letters, and isn't a built-in such as constructor or toString.")
                }
                guard isTruthy(e["description"]), e["description"]?.string != nil else {
                    problems.append("\(there) is { description, value? }.")
                    continue
                }
                guard let value = e["value"] else { continue }
                guard let fields = value.object, !fields.isEmpty else {
                    problems.append("\(there)'s value is an object of { field: { description, type } }; leave it out when it sends nothing.")
                    continue
                }
                for (key, f) in fields.pairs {
                    let field = "\(there)'s \(key)"
                    if let f = f.object { unknown(f, ["description", "type", "names", "all"], field) }
                    if !isWord(key, digits: false) || isBuiltIn(key) {
                        problems.append("\(field) starts with a lower-case letter, holds letters, and isn't a built-in such as constructor or toString.")
                    }
                    let type = f["type"]?.string
                    if event == "change", key == "edit", f.isObject, type != "number" { problems.append("\(field) is a number: a change with an edit is what a person typed.") }
                    guard isTruthy(f["description"]), f["description"]?.string != nil, let type, ["string", "strings", "boolean", "number"].contains(type) else {
                        problems.append("\(field) is { description, type }, and its type is string, strings, boolean or number.")
                        continue
                    }
                    let names = f["names"], isText = type == "string" || type == "strings"
                    if let names, !(isText && kind(of: names.string) == (names == .string("children") ? "children" : "strings")) {
                        problems.append("\(field) names children or one of its strings props, and is text or a list of text.")
                    }
                    if let all = f["all"], !all.isBool || (all == .bool(true) && (type != "strings" || names == nil)) {
                        problems.append("\(field) can say all only for a list of text with names.")
                    }
                }
            }
        }
        return problems
    }

    /// The rules an app's own card components follow too, for everything but the name. Core's `localComponentProblems`.
    private static func specProblems(_ spec: A2UIJSON, _ at: String) -> [String] {
        guard let props = spec["props"]?.object, let description = spec["description"]?.string, !description.isEmpty else {
            return ["\(at): is { description, props }."]
        }
        let kinds = ["string", "strings", "children", "enum", "boolean", "level", "terms"]
        var problems: [String] = []
        for (key, prop) in props.pairs {
            guard isWord(key), !isBuiltIn(key) else {
                problems.append("\(at): prop \(key) starts with a lower-case letter, holds letters and digits, and isn't a built-in such as constructor or toString.")
                continue
            }
            guard prop["description"]?.string != nil, let type = prop["type"]?.object, let kind = type["kind"]?.string else {
                problems.append("\(at): prop \(key) is { description, type: { kind } }.")
                continue
            }
            let fallback = type["default"]
            if !kinds.contains(kind) {
                problems.append("\(at): prop \(key) is \(kind); a local component's props are \(kinds.joined(separator: ", ")).")
            } else if kind == "enum" {
                let values = type["values"]?.array ?? []
                let isListed = fallback.map { given in values.contains { same($0, given) } } ?? false
                if !isListed || !values.allSatisfy({ $0.string != nil }) { problems.append("\(at): prop \(key) is an enum with values and a default among them.") }
            } else if (kind == "boolean" && fallback?.isBool != true) || (kind == "level" && ![1, 2, 3].contains(fallback?.number)) {
                problems.append("\(at): prop \(key) needs its default.")
            }
        }
        return problems
    }

    /// Letters, and digits unless `digits` is false, after a first letter that is a capital or isn't.
    private static func isWord(_ text: some StringProtocol, capital: Bool = false, digits: Bool = true) -> Bool {
        func isLower(_ c: UInt8) -> Bool { (0x61...0x7A).contains(c) }
        func isUpper(_ c: UInt8) -> Bool { (0x41...0x5A).contains(c) }
        guard let first = text.utf8.first, capital ? isUpper(first) : isLower(first) else { return false }
        return text.utf8.dropFirst().allSatisfy { isLower($0) || isUpper($0) || (digits && (0x30...0x39).contains($0)) }
    }

    /// A name every JavaScript object has already, which web can't tell from one of the part's own.
    private static func isBuiltIn(_ name: String) -> Bool {
        ["constructor", "hasOwnProperty", "isPrototypeOf", "propertyIsEnumerable", "toLocaleString", "toString", "valueOf"].contains(name)
    }
}

extension A2UIJSON {
    fileprivate var isBool: Bool { if case .bool = self { true } else { false } }
}
