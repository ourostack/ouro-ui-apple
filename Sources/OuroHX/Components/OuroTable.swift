public import SwiftUI

/// How a column's words line up, as web's `Table` `align`: the start of the line, or the end for numbers.
public enum OuroTableAlignment: String, CaseIterable, Sendable {
    case start, center, end

    var horizontal: HorizontalAlignment {
        switch self {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    var frame: Alignment {
        switch self {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }
}

public enum OuroSortDirection: String, CaseIterable, Sendable {
    case ascending, descending

    var reversed: OuroSortDirection { self == .ascending ? .descending : .ascending }
}

/// Which column a table is sorted by, and which way.
public struct OuroTableSort: Equatable, Sendable {
    public var key: String
    public var direction: OuroSortDirection

    public init(key: String, direction: OuroSortDirection = .ascending) {
        self.key = key
        self.direction = direction
    }
}

/// One column of an ``OuroTable``, web's `TableColumn`.
public struct OuroTableColumn<Row>: Identifiable {
    public let key: String
    public let header: String
    public let align: OuroTableAlignment
    public let sortable: Bool
    let text: (Row) -> String
    let sortValue: ((Row) -> String)?
    public var id: String { key }

    /// - Parameters:
    ///   - text: The cell's words for a row.
    ///   - sortValue: What the column sorts by when that is not the words (an ISO date for "Yesterday"); numbers
    ///     within it sort as numbers.
    public init(_ header: String, key: String? = nil, align: OuroTableAlignment = .start, sortable: Bool = false, sortValue: ((Row) -> String)? = nil, text: @escaping (Row) -> String) {
        if sortable { OuroAccessibleName.check(header, as: "OuroTableColumn's header") }
        self.key = key ?? header
        self.header = header
        self.align = align
        self.sortable = sortable
        self.text = text
        self.sortValue = sortValue
    }
}

/// The resolved colours of a table as seen. Headers and cells read at 5:1 (7:1 under increased contrast), core claim
/// `contrast.text`, on the page and on a striped row; the rules between rows and the sort arrow are graphics, so the
/// arrow reads at 3:1 (WCAG 1.4.11).
public struct OuroTablePalette: Sendable {
    public var header: Color.Resolved
    public var cell: Color.Resolved
    public var caption: Color.Resolved
    public var rule: Color.Resolved
    public var stripe: Color.Resolved
    public var arrow: Color.Resolved
    public var ring: Color.Resolved
    public var surface: Color.Resolved

    public init(style: OuroHXStyle) {
        let c = style.colors
        let page = OuroInk.r(c.background)
        let graphic = style.contrast == .increased ? OuroColor.increasedLineContrast : 3
        let target = OuroInk.target(style)
        surface = page
        stripe = OuroColor.mix(page, OuroInk.r(c.muted), 0.5)
        header = OuroColor.push(OuroInk.r(c.mutedForeground), against: page, to: target, alsoAgainst: stripe)
        cell = OuroColor.push(OuroInk.r(c.foreground), against: page, to: target, alsoAgainst: stripe)
        caption = OuroInk.readable(OuroInk.r(c.foreground), on: page, style)
        rule = OuroColor.push(OuroInk.r(c.border), against: page, to: style.contrast == .increased ? graphic : 1.2, alsoAgainst: stripe)
        arrow = OuroColor.push(OuroInk.r(c.foreground), against: page, to: graphic, alsoAgainst: stripe)
        ring = OuroColor.push(OuroInk.r(c.ring), against: page, to: graphic)
    }
}

/// Sorting, sizing and wording every ``OuroTable`` shares, as data.
public enum OuroTableMetrics {
    /// A row's least height: 44 points to touch (core claim `target.touch`) and 36 with a pointer, `dense` 32.
    public static func rowHeight(dense: Bool, input: OuroInput) -> CGFloat {
        dense ? 32 : (input == .touch ? 44 : 36)
    }

    public static let cellPadding: CGFloat = 12

    /// The sort a press of a sortable header makes: ascending first, then it reverses on each press.
    public static func next(after current: OuroTableSort?, pressing key: String) -> OuroTableSort {
        guard let current, current.key == key else { return OuroTableSort(key: key) }
        return OuroTableSort(key: key, direction: current.direction.reversed)
    }

    /// `rows` ordered by `column` in `direction`. Words compare as people read them ("2" before "10", case and
    /// accents aside) and rows that tie keep their order.
    public static func sorted<Row>(_ rows: [Row], by column: OuroTableColumn<Row>, direction: OuroSortDirection) -> [Row] {
        let keyed = rows.enumerated().map { ($0.offset, $0.element, (column.sortValue ?? column.text)($0.element)) }
        let ordered = keyed.sorted { a, b in
            let result = a.2.localizedStandardCompare(b.2)
            if result == .orderedSame { return a.0 < b.0 }
            return direction == .ascending ? result == .orderedAscending : result == .orderedDescending
        }
        return ordered.map(\.1)
    }

    /// What VoiceOver reads as a sortable header's value.
    public static func sortValue(_ direction: OuroSortDirection?) -> String {
        switch direction {
        case .ascending?: "Sorted ascending"
        case .descending?: "Sorted descending"
        case nil: "Not sorted"
        }
    }

    /// What VoiceOver hears after a sort changes.
    public static func announcement(header: String, direction: OuroSortDirection) -> String {
        "Sorted by \(header), \(direction.rawValue)"
    }

    /// What VoiceOver reads for a cell: its words, with its column first beyond the row header, so a row read alone
    /// still says what each value is.
    public static func cellLabel(header: String, text: String, isRowHeader: Bool) -> String {
        isRowHeader ? text : "\(header), \(text)"
    }
}

/// Ouro HX's data table: a caption, column headers and rows, web's `Table`.
///
/// ```swift
/// OuroTable("Orders", columns: [
///     OuroTableColumn("Customer", sortable: true) { $0.customer },
///     OuroTableColumn("Total", align: .end, sortable: true, sortValue: { String($0.cents) }) { $0.totalText },
/// ], rows: orders, defaultSort: OuroTableSort(key: "Total", direction: .descending))
/// ```
///
/// The table scrolls sideways inside its own region when it is wider than its space, so the page never does. A
/// `sortable` column sorts the rows when its header is pressed and reverses them on the next press; pass `sort` to
/// control it (to sort on a server, or by more than one column) and the rows are shown in the order you give. The
/// first column is each row's header. `striped`, `dense` and `hideCaption` (it stays for VoiceOver) change how it
/// reads. VoiceOver hears the table by its caption, each header as a header with "Sorted ascending" or "Not sorted",
/// and each cell with its column ("Time, 20 min"). It does not page or filter. Use ``OuroDescriptionList`` instead for
/// one thing's details as terms and values, and ``OuroItemGroup`` for a list that needs no columns, which reads
/// better on a phone.
public struct OuroTable<Row: Identifiable>: View {
    let caption: String
    let columns: [OuroTableColumn<Row>]
    let rows: [Row]
    let controlled: Binding<OuroTableSort?>?
    let striped: Bool
    let dense: Bool
    let hideCaption: Bool
    @State private var own: OuroTableSort?
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        _ caption: String,
        columns: [OuroTableColumn<Row>],
        rows: [Row],
        sort: Binding<OuroTableSort?>? = nil,
        defaultSort: OuroTableSort? = nil,
        striped: Bool = false,
        dense: Bool = false,
        hideCaption: Bool = false
    ) {
        OuroAccessibleName.check(caption, as: "OuroTable's caption")
        self.caption = caption
        self.columns = columns
        self.rows = rows
        self.controlled = sort
        self.striped = striped
        self.dense = dense
        self.hideCaption = hideCaption
        self._own = State(initialValue: defaultSort)
    }

    private var sort: OuroTableSort? { controlled?.wrappedValue ?? own }

    private var shown: [Row] {
        guard controlled == nil, let sort, let column = columns.first(where: { $0.key == sort.key && $0.sortable }) else { return rows }
        return OuroTableMetrics.sorted(rows, by: column, direction: sort.direction)
    }

    private func press(_ column: OuroTableColumn<Row>) {
        let next = OuroTableMetrics.next(after: sort, pressing: column.key)
        if let controlled { controlled.wrappedValue = next } else { own = next }
        OuroAnnounce.post(OuroTableMetrics.announcement(header: column.header, direction: next.direction), priority: .default)
    }

    public var body: some View {
        let palette = OuroTablePalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        VStack(alignment: .leading, spacing: 8) {
            if !hideCaption {
                Text(caption).font(.headline).foregroundStyle(Color(palette.caption)).accessibilityHidden(true)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(columns) { column in header(column, palette) }
                    }
                    rule(palette)
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                        GridRow {
                            ForEach(Array(columns.enumerated()), id: \.element.id) { position, column in
                                cell(column.text(row), column: column, isRowHeader: position == 0, striped: striped && index.isMultiple(of: 2) == false, palette)
                            }
                        }
                        rule(palette)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .animation(OuroMotion.animation(.layout, reduceMotion: reduceMotion), value: sort)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(caption))
    }

    private func rule(_ palette: OuroTablePalette) -> some View {
        Rectangle().fill(Color(palette.rule)).frame(height: 1).gridCellColumns(columns.count)
    }

    @ViewBuilder
    private func header(_ column: OuroTableColumn<Row>, _ palette: OuroTablePalette) -> some View {
        let direction = sort?.key == column.key ? sort?.direction : nil
        let label = HStack(spacing: 4) {
            Text(column.header).font(.footnote.weight(.semibold)).foregroundStyle(Color(palette.header))
            if column.sortable {
                Image(systemName: direction == .descending ? "arrow.down" : "arrow.up")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color(palette.arrow))
                    .opacity(direction == nil ? 0.35 : 1)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, OuroTableMetrics.cellPadding)
        .frame(
            minWidth: column.sortable ? OuroTableMetrics.rowHeight(dense: false, input: .current) : nil,
            minHeight: OuroTableMetrics.rowHeight(dense: dense, input: .current),
            alignment: column.align.frame
        )
        .frame(maxWidth: .infinity, alignment: column.align.frame)
        if column.sortable {
            Button { press(column) } label: { label.contentShape(Rectangle()) }
                .buttonStyle(.ouroPress)
                .ouroKeyStop(.inside) { press(column) }
                .gridColumnAlignment(column.align.horizontal)
                .accessibilityLabel(Text(column.header))
                .accessibilityValue(Text(OuroTableMetrics.sortValue(direction)))
                .accessibilityHint(Text("Sorts the rows by \(column.header)"))
                .accessibilityAddTraits(.isHeader)
        } else {
            label
                .gridColumnAlignment(column.align.horizontal)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func cell(_ text: String, column: OuroTableColumn<Row>, isRowHeader: Bool, striped: Bool, _ palette: OuroTablePalette) -> some View {
        Text(text)
            .font(.body.weight(isRowHeader ? .medium : .regular))
            .foregroundStyle(Color(palette.cell))
            .padding(.horizontal, OuroTableMetrics.cellPadding)
            .padding(.vertical, 4)
            .frame(minHeight: OuroTableMetrics.rowHeight(dense: dense, input: .current), alignment: column.align.frame)
            .frame(maxWidth: .infinity, alignment: column.align.frame)
            .background(striped ? Color(palette.stripe) : Color.clear)
            .accessibilityLabel(Text(OuroTableMetrics.cellLabel(header: column.header, text: text, isRowHeader: isRowHeader)))
    }
}
