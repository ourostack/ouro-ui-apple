public import OuroA2UI
public import SwiftUI

/// Preview: draws an ``OuroApp``'s screen from Ouro's parts and your own, so no view of yours has to read the tree.
///
/// Give the host the same catalog as its rules, so that a tree with a part neither has is never drawn:
///
/// ```swift
/// static let host = makeHost()
///
/// static func makeHost() -> OuroAppHost {
///     let brain = ListBrain()
///     return OuroAppHost(store: store, rules: OuroScreenCatalog()) { await brain.reply(to: $0) }
/// }
///
/// OuroApp(host) { screen in
///     OuroAppParts(screen)
/// } fallback: { page in
///     FallbackPage(page: page)
/// }
/// ```
///
/// `components` says how your own parts draw, by name, such as `App.Wheel`. One that isn't there stops a debug build and
/// draws nothing in a release. A part with words to put back after a refusal reads `screen.refusals` in its component. When
/// the shared code asks for focus on a `Screen.Button` or a `Screen.TextField`, it gets it; a part of your own reads `screen.focus`.
public struct OuroAppParts: View {
    private let screen: OuroAppScreen
    private let components: [String: OuroScreenComponent]

    public init(_ screen: OuroAppScreen, components: [String: OuroScreenComponent] = [:]) {
        self.screen = screen
        self.components = components
        let missing = screen.tree.undrawn(by: Set(components.keys))
        assert(missing.isEmpty, missing.map(\.message).joined(separator: " "))
    }

    public var body: some View {
        OuroScreenDrawing(tree: screen.tree, components: components, focus: screen.focus.map { OuroScreenFocus(id: $0.id, turn: $0.turn) }, words: screen.words, answers: screen.answers) { [send = screen.send] event in
            send(OuroAppEvent(event))
        }
    }
}

/// Core's rules for an app's own screen are the host's rules too.
extension OuroScreenCatalog: OuroAppScreenRules {
    public func problems(in tree: ComposedNode) -> [String] { treeProblems(tree.json).map(\.description) }

    public func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] {
        guard let json = event.screenJSON else { return ["An event can't hold bytes."] }
        return eventProblems(json, on: tree, drawn: drawn).map(\.description)
    }
}

extension OuroAppEvent {
    init(_ event: OuroScreenEvent) {
        self.init(id: event.id, event.event, value: event.value.map { Dictionary($0.pairs.map { ($0, OuroAppValue($1)) }) { _, last in last } },
                  origin: event.origin?.rawValue)
    }

    /// The event as core checks it, or nil when it holds bytes, which JSON can't.
    fileprivate var screenJSON: A2UIJSON? {
        var json: A2UIObject = ["id": .string(id), "event": .string(name)]
        if let value {
            guard let value = OuroAppValue.object(value).screenJSON else { return nil }
            json["value"] = value
        }
        if let origin { json["origin"] = .string(origin) }
        return .object(json)
    }
}

extension OuroAppValue {
    fileprivate init(_ json: A2UIJSON) {
        switch json {
        case .null: self = .null
        case .bool(let value): self = .bool(value)
        case .number(let value): self = .plain(value)
        case .string(let value): self = .string(value)
        case .array(let value): self = .array(value.map { OuroAppValue($0) })
        case .object(let value): self = .object(Dictionary(value.pairs.map { ($0, OuroAppValue($1)) }) { _, last in last })
        }
    }

    fileprivate var screenJSON: A2UIJSON? {
        switch self {
        case .null: return .null
        case .bool(let value): return .bool(value)
        case .integer(let value): return .number(Double(value))
        case .number(let value): return .number(value)
        case .string(let value): return .string(value)
        case .bytes: return nil
        case .array(let value):
            let all = value.compactMap(\.screenJSON)
            return all.count == value.count ? .array(all) : nil
        case .object(let value):
            var object = A2UIObject()
            for key in value.keys.sorted() {
                guard let json = value[key]?.screenJSON else { return nil }
                object[key] = json
            }
            return .object(object)
        }
    }
}
