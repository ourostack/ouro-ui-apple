import OuroA2UI
import OuroHX
import SwiftUI

/// A whole page of an app's own, drawn from a tree by `OuroScreen` and opened over the gallery: the page brings its own bar and
/// scrolls itself. `-pageFill 6b3f1d` gives its bar that colour.
final class PagesGalleryPage: GalleryComponentPage {
    override class var page: String { "page" }
    override class var title: String { "Page (preview)" }
    @MainActor override class var content: AnyView { AnyView(PagesPage()) }
}

private struct PagesPage: View {
    @State private var open = UserDefaults.standard.bool(forKey: "open")
    @State private var fill = UserDefaults.standard.string(forKey: "pageFill").map { "#\($0)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OuroButton("Open a page") { fill = nil; open = true }
            OuroButton("Open a page with a colour of its own", variant: .soft) { fill = "#6b3f1d"; open = true }
        }
        #if os(macOS)
        .sheet(isPresented: $open) { VisitsPage(fill: fill).frame(width: 420, height: 560) }
        #else
        .fullScreenCover(isPresented: $open) { VisitsPage(fill: fill) }
        #endif
    }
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
