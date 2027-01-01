import OuroA2UI
import OuroHX
import SwiftUI

/// An app's own screen, drawn from a tree by `OuroScreen`. What answers each press is the page's stand-in for shared code.
final class AppScreenGalleryPage: GalleryComponentPage {
    override class var page: String { "screen" }
    override class var title: String { "App screen (preview)" }
    @MainActor override class var content: AnyView { AnyView(AppScreenPage()) }
}

struct AppScreenPage: View {
    @State private var photos = 3
    @State private var isSent = false
    @State private var problems: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OuroScreen(tree) { event in
                switch event.id {
                case "send": isSent = true
                case "more": photos += 2
                case "delete": photos = 0
                default: break
                }
                return tree
            } onProblems: { problems = $0.map(\.message) }
            ForEach(problems, id: \.self) { Text($0) }
        }
    }

    private var tree: ComposedNode {
        let photosLeft = photos == 0 ? "No photos" : "\(photos) photos"
        return part("screen", "Stack", [:], [
            part("photos", "Text", ["text": .string(photosLeft)]),
            button("more", "Add 2 photos", ["variant": .string("outline")]),
            button("delete", photos == 0 ? "Delete photos" : "Delete \(photos) photos", ["tone": .string("destructive"), "exact": .bool(true), "disabled": .bool(photos == 0)]),
            button("send", isSent ? "Sent" : "Send", ["disabled": .bool(isSent)]),
            button("later", "Remind me later", ["tone": .string("secondary"), "variant": .string("soft"), "size": .string("sm")]),
            button("skip", "Skip", ["variant": .string("plain"), "size": .string("lg")]),
            button("saving", "Saving", ["busy": .bool(true)]),
        ])
    }

    private func part(_ id: String, _ component: String, _ props: A2UIObject, _ children: [ComposedNode] = []) -> ComposedNode {
        ComposedNode(id: id, component: component, props: props, children: children)
    }

    private func button(_ id: String, _ label: String, _ more: [String: A2UIJSON]) -> ComposedNode {
        var props: A2UIObject = ["label": .string(label)]
        for name in more.keys.sorted() { props[name] = more[name] }
        return part(id, "Screen.Button", props)
    }
}
