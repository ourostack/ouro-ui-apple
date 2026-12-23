import Observation
public import SwiftUI

/// `@State` that is still there after the layout is swapped.
///
/// SwiftUI ties `@State` to a view's place in the layout. An app that draws one layout on a closed iPhone Duo and
/// another on an open one, or a tab bar in a narrow window and a sidebar in a wide one, builds its pages again at the
/// switch: an open sheet closes and what was typed is lost. Keep those values here instead:
///
/// ```swift
/// @OuroKeptState private var picking = false
/// @OuroKeptState private var chosen: Set<Pal.ID> = []
/// ```
///
/// - The values live in the nearest ``SwiftUICore/View/ouroKeepsState()`` around the view. An ``OuroFoldReader`` is
///   one already; around a switch on size class, put the modifier outside the switch. With neither, this is `@State`.
/// - A value is found again by where it is declared, so the view must be the same type in both layouts. Views of one
///   type on screen together, such as rows of a list, would share it: give each a name of its own
///   (`_note = OuroKeptState(wrappedValue: "", "note.\(id)")`), or use `@State`.
/// - It outlives its view. Inside an `.ouroSheet` or `.ouroFoldSheet` it is forgotten when the sheet closes, so the
///   sheet opens empty the next time; anywhere else, set it back yourself. A view that appears with its sheet already
///   open is taken for a swapped layout, and the sheet keeps what it held.
@propertyWrapper public struct OuroKeptState<Value>: DynamicProperty {
    private let name: String
    @Environment(\.ouroKeptStates) private var states
    @Environment(\.ouroKeptScope) private var scope
    /// Used where nothing around the view keeps state.
    @State private var own: Value
    private let initial: Value

    public init(wrappedValue: Value, _ name: String? = nil, file: StaticString = #fileID, line: UInt = #line, column: UInt = #column) {
        initial = wrappedValue
        self.name = name ?? "\(file):\(line):\(column)"
        _own = State(initialValue: wrappedValue)
    }

    private var box: OuroKeptBox<Value>? { states?.box(scope + name, initial: initial) }

    public var wrappedValue: Value {
        get { box?.value ?? own }
        nonmutating set { if let box { box.value = newValue } else { own = newValue } }
    }

    public var projectedValue: Binding<Value> { box.map { Bindable($0).value } ?? $own }
}

extension View {
    /// Keeps every ``OuroKeptState`` inside while the layout inside is swapped, for as long as this view is on screen.
    /// Put it outside the switch:
    ///
    /// ```swift
    /// Group { if sizeClass == .compact { TabShell() } else { SidebarShell() } }
    ///     .ouroKeepsState()
    /// ```
    ///
    /// Inside another one, or inside an ``OuroFoldReader``, the outer one keeps the state.
    public func ouroKeepsState() -> some View { modifier(OuroKeepsState()) }
}

private struct OuroKeepsState: ViewModifier {
    @Environment(\.ouroKeptStates) private var outer
    @State private var states = OuroKeptStates()

    func body(content: Content) -> some View { content.environment(\.ouroKeptStates, outer ?? states) }
}

@Observable final class OuroKeptBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

/// The values kept, by scope and name. A sheet's content has a scope of its own (`scope(in:of:)`).
@Observable final class OuroKeptStates {
    @ObservationIgnored private var boxes: [String: AnyObject] = [:]
    /// The view whose system sheet is on screen, by the sheet's scope.
    private var presenting: [String: ObjectIdentifier] = [:]

    /// Whether this view's system sheet may open. While the last layout's is still closing it may not: opened then, by
    /// a layout that is itself about to go (a Duo passes through one as it opens), iOS leaves it on screen for good.
    func mayPresent(_ scope: String, by owner: OuroBookSheetItem) -> Bool {
        presenting[scope].map { $0 == ObjectIdentifier(owner) } ?? true
    }

    func presented(_ scope: String, by owner: OuroBookSheetItem) { presenting[scope] = ObjectIdentifier(owner) }

    func withdrawn(_ scope: String, by owner: OuroBookSheetItem) {
        if presenting[scope] == ObjectIdentifier(owner) { presenting[scope] = nil }
    }

    func box<Value>(_ key: String, initial: Value) -> OuroKeptBox<Value> {
        if let kept = boxes[key] as? OuroKeptBox<Value> { return kept }
        let box = OuroKeptBox(initial)
        boxes[key] = box
        return box
    }

    func forget(scope: String) { boxes = boxes.filter { !$0.key.hasPrefix(scope) } }

    /// The scope of a sheet, by its content's type: the same sheet in either layout. Rows that each have the sheet share
    /// it, so it is forgotten as a sheet opens as well as when it closes: a row that went with its sheet open leaves
    /// nothing for the next.
    static func scope(in outer: String, of content: Any.Type) -> String { "\(outer)\(ObjectIdentifier(content))/" }
}

extension View {
    /// Around a system sheet's content: tells `kept` when it is on screen and when it has gone. On iOS only, where a
    /// sheet can be left behind; a Mac does not always say that a sheet has gone, and the next would wait for good.
    func ouroPresented(_ scope: String, by owner: OuroBookSheetItem, in kept: OuroKeptStates?) -> some View {
        #if os(iOS)
        onAppear { kept?.presented(scope, by: owner) }.onDisappear { kept?.withdrawn(scope, by: owner) }
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    @Entry var ouroKeptStates: OuroKeptStates? = nil
    @Entry var ouroKeptScope = ""
}
