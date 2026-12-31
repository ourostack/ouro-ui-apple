import OuroHX
import SwiftUI

final class KeyboardFieldsGalleryPage: GalleryComponentPage {
    override class var page: String { "keyboardfields" }
    override class var title: String { "Fields and the keyboard" }
    override class var aliases: [String] { ["keyboardfield", "keyboard-fields"] }
    @MainActor override class var content: AnyView {
        // `-keyboardFields <case>` shows one of the harder cases instead, for KeyboardFieldTests.
        UserDefaults.standard.string(forKey: "keyboardFields").map { AnyView(KeyboardFieldsCase(name: $0)) } ?? AnyView(KeyboardFieldsPage())
    }
}

/// Fields low on a page that scrolls, where the keyboard comes up over them: a medium one with a description and a
/// large one with an error.
struct KeyboardFieldsPage: View {
    @OuroKeptState private var email = ""
    @OuroKeptState private var servings = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Color.clear.frame(height: 320)
            OuroTextField("Email", text: $email, placeholder: "you@example.com", description: "We send your recipes here.", type: .email)
            OuroTextField("Servings", text: $servings, error: "Say how many it serves.", size: .lg)
                // As an app names a field for its own tests: the check must still find what it paints.
                .accessibilityIdentifier("keyboard.servings")
            // Room to scroll the last field clear.
            Color.clear.frame(height: 320)
        }
    }
}

/// A field in the places where it can't simply all be shown: too tall for the room above the keyboard (`tall`), in a sheet
/// (`sheet`), in a scroll view inside a sheet (`nested`), in a sheet opened from that sheet (`inner`), in a page whose
/// app changes the text by itself (`app`), in a short scroll view low on such a page, whose error changes too (`short`),
/// in a short sheet the app adds lines to (`lines`), and in a full-height one where it adds them above the field (`above`).
private struct KeyboardFieldsCase: View {
    let name: String
    @OuroKeptState private var first = ""
    @OuroKeptState private var second = ""
    @OuroKeptState private var open = true
    @OuroKeptState private var inner = false
    @OuroKeptState private var ticks = 0
    private let long = "Say what it is in a few words, the way you would to a friend who has never cooked it before."

    var body: some View {
        switch name {
        case "tall": page(low: true) { OuroTextField("First", text: $first, description: long, error: "Say a little more.") }
        case "app": page(low: true) { OuroTextField("First", text: $first).task { await addDots() } }
        case "short":
            page(low: true) {
                ScrollView {
                    VStack(alignment: .leading) {
                        Color.clear.frame(height: 120)
                        OuroTextField("First", text: $first, error: ticks.isMultiple(of: 2) ? "Say a little more." : "Say a little more,\nor leave it out.").task { await addDots() }
                        Color.clear.frame(height: 200)
                    }
                    .padding(8)
                }
                .frame(height: 180)
                .accessibilityIdentifier("keyboard.inner")
            }
        default:
            Color.clear.frame(height: 200).ouroSheet(isPresented: $open, title: "Recipe", detents: name == "above" ? [.large] : nil) {
                switch name {
                case "nested":
                    TurnsCounted()
                    ScrollView { page { OuroTextField("First", text: $first, description: "In a list of its own.") } }.frame(height: 300).accessibilityIdentifier("keyboard.inner")
                case "lines":
                    OuroTextField("First", text: $first).task { await addDots() }
                        // And soon after each key, as an app that saves as you type does.
                        .onChange(of: first) {
                            Task {
                                try? await Task.sleep(for: .milliseconds(500))
                                ticks += 1
                            }
                        }
                    Text(Array(repeating: "Saved.", count: 1 + ticks).joined(separator: "\n")).accessibilityIdentifier("keyboard.lines")
                case "above":
                    // Enough of them to fill the room above the keyboard, long enough after a key that they aren't its doing.
                    Text(Array(repeating: "Saved.", count: 1 + ticks * 12).joined(separator: "\n")).accessibilityIdentifier("keyboard.above")
                    page {
                        OuroTextField("First", text: $first)
                            .onChange(of: first) {
                                Task {
                                    try? await Task.sleep(for: .seconds(6))
                                    ticks += 1
                                }
                            }
                    }
                case "inner":
                    OuroButton("Open") { inner = true }
                        .sheet(isPresented: $inner) {
                            ScrollView { page { OuroTextField("First", text: $first, description: "In a sheet of its own.") }.padding() }
                        }
                default:
                    page {
                        OuroTextField("First", text: $first, description: long)
                        OuroTextField("Second", text: $second, description: long)
                    }
                }
            }
        }
    }

    private func addDots() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if !first.isEmpty {
                ticks += 1
                if name != "lines" { first += "." }
            }
        }
    }

    /// `low` puts the fields where the keyboard comes up over them on an iPad too: a 13-inch one's starts 973 points down.
    private func page(low: Bool = false, @ViewBuilder _ fields: () -> some View) -> some View {
        #if os(iOS)
        let pad = low && UIDevice.current.userInterfaceIdiom == .pad
        #else
        let pad = false
        #endif
        return VStack(alignment: .leading, spacing: 20) {
            Color.clear.frame(height: pad ? 760 : 320)
            fields()
            Color.clear.frame(height: pad ? 1200 : 480)
        }
    }
}

/// How many times the sheet around it has turned back while it moved, so a test sees a lurch that is over between two looks.
private struct TurnsCounted: View {
    @State private var turns = 0
    @State private var furthest: CGFloat?
    @State private var goingUp: Bool?

    var body: some View {
        Color.clear.frame(height: 1)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { moved(to: $0) }
            .accessibilityElement()
            .accessibilityLabel("Turns")
            .accessibilityValue("\(turns)")
            .accessibilityIdentifier("keyboard.turns")
    }

    private func moved(to y: CGFloat) {
        guard let last = furthest else { return furthest = y }
        let up = y < last
        if up == goingUp { return furthest = y }
        // A few points back is the end of a movement coming to rest.
        guard abs(y - last) > 4 else { return }
        if goingUp != nil { turns += 1 }
        goingUp = up
        furthest = y
    }
}
