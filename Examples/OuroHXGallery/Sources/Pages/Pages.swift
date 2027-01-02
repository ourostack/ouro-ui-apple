import OuroA2UI
import OuroHX
import SwiftUI

/// A whole page of an app's own, drawn from a tree by `OuroScreen` and opened over the gallery: the page brings its own bar and
/// scrolls itself. `-pageFill 6b3f1d` gives its bar that colour. `-pageKind footer` opens a form whose button stays at the
/// bottom, and `-pageKind noBar` a step of a first run, with no bar.
final class PagesGalleryPage: GalleryComponentPage {
    override class var page: String { "page" }
    override class var title: String { "Page (preview)" }
    @MainActor override class var content: AnyView { AnyView(PagesPage()) }
}

private enum PageKind: String { case visits, footer, noBar }

private struct PagesPage: View {
    @State private var open = UserDefaults.standard.bool(forKey: "open")
    @State private var kind = UserDefaults.standard.string(forKey: "pageKind").flatMap(PageKind.init) ?? .visits
    @State private var fill = UserDefaults.standard.string(forKey: "pageFill").map { "#\($0)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OuroButton("Open a page") { show(.visits) }
            OuroButton("Open a page with a colour of its own", variant: .soft) { show(.visits, fill: "#6b3f1d") }
            OuroButton("Open a page with its button at the bottom", variant: .soft) { show(.footer) }
            OuroButton("Open a page with no bar", variant: .soft) { show(.noBar) }
        }
        #if os(macOS)
        .sheet(isPresented: $open) { page.frame(width: 420, height: 560) }
        #else
        .fullScreenCover(isPresented: $open) { page }
        #endif
    }

    private func show(_ kind: PageKind, fill: String? = nil) { (self.kind, self.fill, open) = (kind, fill, true) }

    @ViewBuilder private var page: some View {
        switch kind {
        case .visits: VisitsPage(fill: fill)
        case .footer: OrderPage()
        case .noBar: RemindersPage()
        }
    }
}

/// Fields enough to scroll behind the button that sends them.
private struct OrderPage: View {
    private static let fields = ["Name", "Street", "City", "Postcode", "Phone", "Flavour", "Note"]
    @State private var typed = Array(repeating: "", count: fields.count)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OuroPage("Your order") {
            ForEach(Self.fields.indices, id: \.self) { OuroTextField(Self.fields[$0], text: $typed[$0]) }
        } footer: {
            OuroButton("Order") { dismiss() }
            Text("You pay when it comes").font(.footnote)
        }
        .overlay(alignment: .topLeading) { GallerySettingMarker().allowsHitTesting(false) }
    }
}

private struct RemindersPage: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OuroScreen(tree) { event in
            if ["set-up", "not-now"].contains(event.id) { dismiss() }
            return tree
        } onProblems: { assertionFailure($0.map(\.message).joined(separator: "\n")) }
        .overlay(alignment: .bottomLeading) { GallerySettingMarker().allowsHitTesting(false) }
    }

    private let tree: ComposedNode = {
        func text(_ id: String, _ words: String) -> ComposedNode { ComposedNode(id: id, component: "Text", props: ["text": .string(words)]) }
        func button(_ id: String, _ label: String, _ variant: String) -> ComposedNode {
            ComposedNode(id: id, component: "Screen.Button", props: ["label": .string(label), "variant": .string(variant)])
        }
        return ComposedNode(id: "page", component: "Screen.Page", props: [
            "title": .string("Reminders"), "hideTitle": .bool(true), "footer": .array([.string("not-now"), .string("later")]),
        ], children: [
            ComposedNode(id: "heading", component: "Heading", props: ["text": .string("One last thing"), "level": .number(1)]),
            text("why", "We can remind you when your order is ready to pick up."),
            button("set-up", "Set it up", "primary"),
            button("not-now", "Not now", "secondary"),
            text("later", "You can do it later in Settings"),
        ])
    }()
}

private struct VisitsPage: View {
    let fill: String?
    @State private var visits = 20
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OuroScreen(tree) { event in
            switch event.id {
            case "page":
                // As long as a quick answer from a server takes.
                try? await Task.sleep(for: .seconds(1))
                visits += 2
            case "close": dismiss()
            // Rows that come in by themselves while somebody reads further down.
            case "visit-10": visits += 2
            default: break
            }
            return tree
        } onProblems: { assertionFailure($0.map(\.message).joined(separator: "\n")) }
        .overlay(alignment: .bottomLeading) { GallerySettingMarker().allowsHitTesting(false) }
    }

    private var tree: ComposedNode {
        var page: A2UIObject = ["title": .string("Visits"), "layout": .string("edge"), "refreshable": .bool(true)]
        if let fill { page["fill"] = .string(fill) }
        let rows = stride(from: visits, to: 0, by: -1).map { visit in
            ComposedNode(id: "visit-\(visit)", component: "Screen.Item", props: [
                "title": .string("Visit \(visit)"),
                "description": .string(visit == 10 ? "Press for 2 new visits at the top" : "Two minutes, all well"),
                "pressable": .bool(visit == 10),
            ])
        }
        let close = ComposedNode(id: "close", component: "Screen.Item", props: ["title": .string("Close"), "pressable": .bool(true)])
        return ComposedNode(id: "page", component: "Screen.Page", props: page, children: rows + [close])
    }
}
