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
///   sheet opens empty the next time; in an ``SwiftUICore/View/ouroKeptPage(_:)``, once the person
///   has left the page; anywhere else, set it back yourself. A view that appears with its sheet already open is taken
///   for a swapped layout, and the sheet keeps what it held.
/// - A page you push that has one goes in ``OuroPushedPage``, or SwiftUI can rebuild it without end as it opens.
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
    /// Keeps every ``OuroKeptState``, scroll place (``SwiftUICore/View/ouroKeepsScroll(_:position:file:line:column:)``) and
    /// focused field (`.ouroKeepsFocus`) inside while the layout inside is swapped, for as long as this view is on screen.
    /// Put it outside the switch:
    ///
    /// ```swift
    /// Group { if sizeClass == .compact { TabShell() } else { SidebarShell() } }
    ///     .ouroKeepsState()
    /// ```
    ///
    /// Inside another one, or inside an ``OuroFoldReader``, the outer one keeps the state.
    ///
    /// Scroll places, focus and pages (``SwiftUICore/View/ouroKeptPage(_:)``) are handed over only when the layout changes,
    /// which this knows from the size class. An app that chooses its layout by something else says what:
    /// ``SwiftUICore/View/ouroKeepsState(layout:)``.
    public func ouroKeepsState() -> some View { modifier(OuroKeepsState(layout: 0)) }

    /// The same for a layout chosen by `layout`, such as whether a Mac window is wide enough for a sidebar.
    public func ouroKeepsState(layout: some Hashable) -> some View { modifier(OuroKeepsState(layout: AnyHashable(layout))) }
}

private struct OuroKeepsState: ViewModifier {
    let layout: AnyHashable
    @Environment(\.ouroKeptStates) private var outer
    @State private var states = OuroKeptStates()
    #if os(iOS) || os(visionOS)
    @Environment(\.horizontalSizeClass) private var width
    #else
    private let width = 0
    #endif

    func body(content: Content) -> some View {
        let states = outer ?? self.states
        content
            .modifier(OuroNotesLayout(layout: [AnyHashable(width), layout], places: states.places))
            .environment(\.ouroKeptStates, states)
            .ouroKeepsCaret(states.places)
    }
}

@Observable final class OuroKeptBox<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

/// The values kept, by scope and name. A sheet's content has a scope of its own (`scope(in:of:)`).
final class OuroKeptStates {
    /// The scroll places and the focused field.
    let places = OuroKeptPlaces()
    private struct Holder {
        weak var sheet: OuroBookSheetItem?
        /// The same one while it is open: a layout can come and go before its sheet is shown, and the next needs it.
        var open: OuroBookSheetItem?
    }
    private var boxes: [String: AnyObject] = [:]
    /// The view that last had each sheet open, by the sheet's scope.
    private var holders: [String: Holder] = [:]

    /// `sheet`'s view has it open now. The layout that had it before takes its own system sheet away once it has gone.
    /// Returns that layout's sheet.
    @MainActor func hold(_ scope: String, _ sheet: OuroBookSheetItem) -> OuroBookSheetItem? {
        let last = holders[scope]?.sheet
        holders[scope] = Holder(sheet: sheet, open: sheet)
        sheet.replaced = false
        sheet.next = nil
        guard let last, last !== sheet else { return nil }
        last.replaced = true
        last.next = sheet
        last.leaveIfReplaced()
        return last
    }

    /// `sheet`'s view has come on screen.
    @MainActor func arrives(_ scope: String, _ sheet: OuroBookSheetItem) {
        let last = holders[scope]?.sheet
        sheet.arrives(after: last === sheet ? nil : last)
    }

    func box<Value>(_ key: String, initial: Value) -> OuroKeptBox<Value> {
        if let kept = boxes[key] as? OuroKeptBox<Value> { return kept }
        let box = OuroKeptBox(initial)
        boxes[key] = box
        return box
    }

    func forget(scope: String) {
        boxes = boxes.filter { !$0.key.hasPrefix(scope) }
        places.forget(scope: scope)
        holders[scope]?.open = nil
    }

    /// The scope of a sheet, by its content's type: the same sheet in either layout. Rows that each have the sheet share
    /// it, so it is forgotten as a sheet opens as well as when it closes: a row that went with its sheet open leaves
    /// nothing for the next.
    static func scope(in outer: String, of content: Any.Type) -> String { "\(outer)\(ObjectIdentifier(content))/" }
}

extension EnvironmentValues {
    @Entry var ouroKeptStates: OuroKeptStates? = nil
    @Entry var ouroKeptScope = ""
}
