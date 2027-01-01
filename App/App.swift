import OuroHX
import SwiftUI

func say(_ s: String) { print("EVENT", s); fflush(stdout) }
let page = UserDefaults.standard.string(forKey: "page") ?? "nested"

@main struct Shelf: App {
    var body: some Scene {
        #if os(macOS)
        WindowGroup { Root().frame(width: 760, height: 640).ouroTheme(.pearl) }.windowResizability(.contentSize)
        #else
        WindowGroup { Root().ouroTheme(.pearl) }
        #endif
    }
}

struct Root: View {
    var body: some View {
        switch page {
        case "nestedroot": NestedRoot()
        case "plain": Plain()
        case "confirm": ConfirmBeside()
        case "field": FromField(many: false)
        case "notes": FromField(many: true)
        case "insheet": Page { InSheet() }
        case "sheets": Page { Sheets() }
        default: Page { Nested() }
        }
    }
}

struct Page<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Nested: View {
    @State var outer = false
    @State var inner = false
    @State var name = ""
    var body: some View {
        OuroButton("Behind one") { say("behind one") }
        OuroButton("Open outer") { outer = true }
        Color.clear.frame(height: 1)
            .ouroDialog("Outer box", isPresented: $outer, description: "The first.") {
                TextField("Outer field", text: $name)
                OuroButton("Open inner") { inner = true }
                    .ouroDialog("Inner box", isPresented: $inner, description: "The second.") {
                        TextField("Inner field", text: $name)
                    } actions: { OuroButton("Inner done") { say("inner done"); inner = false } }
            } actions: { OuroButton("Outer done") { say("outer done"); outer = false } }
            .onChange(of: outer) { say("outer open \(outer)") }
            .onChange(of: inner) { say("inner open \(inner)") }
    }
}

/// Both dialogs on the page's root view, as the guide asks.
struct NestedRoot: View {
    @State var outer = false
    @State var inner = false
    @State var name = ""
    var body: some View {
        Page { OuroButton("Behind one") { say("behind one") }; OuroButton("Open outer") { outer = true } }
            .ouroDialog("Outer box", isPresented: $outer, description: "The first.") {
                TextField("Outer field", text: $name)
                OuroButton("Open inner") { inner = true }
            } actions: { OuroButton("Outer done") { outer = false } }
            .ouroDialog("Inner box", isPresented: $inner, description: "The second.") {
                TextField("Inner field", text: $name)
            } actions: { OuroButton("Inner done") { inner = false } }
            .onChange(of: outer) { say("outer open \(outer)") }
            .onChange(of: inner) { say("inner open \(inner)") }
    }
}

/// A dialog opens while someone types: Command-K stands in for the app opening it by itself.
struct FromField: View {
    let many: Bool
    @State var open = false
    @State var note = ""
    @State var code = ""
    var body: some View {
        Page {
            Button("Ask") { open = true }.keyboardShortcut("k")
            if many { TextEditor(text: $note).frame(height: 120).accessibilityLabel("Note") } else { TextField("Note", text: $note) }
        }
        .ouroDialog("Sign in again", isPresented: $open, description: "It ran out.") {
            TextField("Code", text: $code)
        } actions: { OuroButton("Continue") { open = false } }
        .onChange(of: open) { say("signin open \(open)") }
        .onChange(of: note) { say("note=\(note)") }
        .onChange(of: code) { say("code=\(code)") }
    }
}

/// A dialog inside a sheet, which on a Mac is a window of its own.
struct InSheet: View {
    @State var sheet = false
    @State var inner = false
    @State var name = ""
    var body: some View {
        OuroButton("Open sheet") { sheet = true }
            .ouroSheet(isPresented: $sheet, title: "Edit jar") {
                TextField("Sheet field", text: $name).onChange(of: name) { say("name=\(name)"); if name.hasSuffix("q") { inner = true } }
                Color.clear.frame(height: 260).ouroDialog("Inner box", isPresented: $inner) { TextField("Inner field", text: .constant("")) } actions: { OuroButton("Inner done") { inner = false } }
            }
            .onChange(of: sheet) { say("sheet open \(sheet)") }
            .onChange(of: inner) { say("inner open \(inner)") }
    }
}

/// A sheet over a sheet, opened from a field.
struct Sheets: View {
    @State var one = false
    @State var two = false
    @State var name = ""
    var body: some View {
        OuroButton("Open one") { one = true }
            .ouroSheet(isPresented: $one, title: "Sheet one") {
                TextField("One field", text: $name).onChange(of: name) { say("name=\(name)"); if name.hasSuffix("q") { two = true } }
                    .ouroSheet(isPresented: $two, title: "Sheet two") { TextField("Two field", text: .constant("")) }
            }
            .onChange(of: one) { say("one open \(one)") }
            .onChange(of: two) { say("two open \(two)") }
    }
}

/// No Ouro UI: two views side by side, each with a hidden Escape shortcut, so what iOS does by itself shows.
struct Plain: View {
    @State var outer = false
    @State var inner = false
    var body: some View {
        Page {
            Button("Open outer") { outer = true }
            if outer { Button("Open inner") { inner = true }; Button("Outer done") { outer = false } }
            if inner { Button("Inner done") { inner = false } }
        }
        .background { if outer { Button("") { if inner { inner = false } else { outer = false } }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
        .background { if inner { Button("") { inner = false }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }
}

/// A confirmation beside a dialog, on the root view.
struct ConfirmBeside: View {
    @State var outer = false
    @State var inner = false
    var body: some View {
        Page { OuroButton("Open outer") { outer = true } }
            .ouroDialog("Outer box", isPresented: $outer, description: "The first.") {
                OuroButton("Open inner") { inner = true }
            } actions: { OuroButton("Outer done") { outer = false } }
            .ouroConfirmDialog("Delete it?", isPresented: $inner, confirmLabel: "Inner done") {}
    }
}
