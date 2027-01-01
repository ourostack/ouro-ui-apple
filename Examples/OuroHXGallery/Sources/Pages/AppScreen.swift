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
    @State private var isOpen = false
    @State private var likes = 2
    @State private var name = ""
    @State private var edit = 0
    @State private var greeting = "Nobody to greet yet"
    @State private var problems: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OuroScreen(tree) { event in
                switch event.id {
                case "name" where event.event == "change":
                    name = event.value?["text"]?.string ?? ""
                    edit = Int(event.value?["edit"]?.number ?? 0)
                case "name", "hello": greeting = name.isEmpty ? "Hello" : "Hello, \(name)"
                case "send": isSent = true
                case "more": photos += 2
                case "delete": photos = 0
                case "maya": isOpen.toggle()
                case "like": likes += 1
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
            part("name", "Screen.TextField", ["label": .string("Your name"), "text": .string(name), "edit": .string(String(edit)), "placeholder": .string("Ada"),
                                              "description": .string("Friends see this."), "clearable": .bool(true)]),
            button("hello", "Say hello", [:]),
            part("greeting", "Text", ["text": .string(greeting)]),
            part("photos", "Text", ["text": .string(photosLeft)]),
            button("more", "Add 2 photos", ["variant": .string("outline")]),
            button("delete", photos == 0 ? "Delete photos" : "Delete \(photos) photos", ["tone": .string("destructive"), "exact": .bool(true), "disabled": .bool(photos == 0)]),
            button("send", isSent ? "Sent" : "Send", ["disabled": .bool(isSent)]),
            button("later", "Remind me later", ["tone": .string("secondary"), "variant": .string("soft"), "size": .string("sm")]),
            button("skip", "Skip", ["variant": .string("plain"), "size": .string("lg")]),
            button("saving", "Saving", ["busy": .bool(true)]),
            // The row says where each child goes, by id. The rest go under its words.
            part("maya", "Screen.Item", ["title": .string("Maya"), "description": .string(isOpen ? "Open" : "6 minutes ago"), "variant": .string("outline"), "mediaSize": .string("icon"),
                                         "pressable": .bool(true), "media": .string("face"), "actions": .array([.string("react")])], [
                part("face", "Text", ["text": .string("🐸")]),
                part("likes", "Badge", ["text": .string("\(likes) likes")]),
                button("like", "Like", ["variant": .string("soft"), "size": .string("sm")]),
                button("react", "React", ["variant": .string("outline"), "size": .string("sm")]),
            ]),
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
