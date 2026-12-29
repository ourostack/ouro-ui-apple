import OuroHX
import SwiftUI

func say(_ s: String) { print("EVENT", s); fflush(stdout) }
let page = UserDefaults.standard.string(forKey: "page") ?? "buttons"

@main struct Shelf: App {
    var body: some Scene {
        WindowGroup { Root().frame(width: 760, height: 640).ouroTheme(.pearl) }.windowResizability(.contentSize)
    }
}

struct Root: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch page {
            case "dialog": Dialogs()
            case "confirm": Confirm()
            case "nested": Nested()
            case "insheet": InSheet()
            case "sheets": Sheets()
            case "field": FromField()
            case "select": Selects()
            case "toggles": Toggles()
            default: Buttons()
            }
        }.padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Dialogs: View {
    @State var open = false
    @State var open2 = false
    @State var name = ""
    @State var behind = ""
    var body: some View {
        TextField("Behind field", text: $behind)
        OuroButton("Behind one") { say("behind one") }
        OuroButton("Open rename") { open = true }
        OuroButton("Open hidden") { open2 = true }
        OuroButton("Behind two") { say("behind two") }
        Color.clear.frame(height: 1)
            .ouroDialog("Rename jar", isPresented: $open, description: "Pick a short name.") {
                TextField("Jar name", text: $name)
                OuroButton("Suggest") { say("suggest") }
            } actions: {
                OuroButton("Save") { say("save name=\(name)"); open = false }
            }
            .onChange(of: open) { say("rename open \(open)") }
        Hidden(open: $open2)
    }
}

struct Hidden: View {
    @Binding var open: Bool
    var body: some View {
        #if NEWAPI
        Color.clear.frame(height: 1).ouroDialog("Secret title", isPresented: $open, description: "Only words.", hideTitle: true, onClose: { say("closed by \($0)") }) {
            Text("Hidden body")
        } actions: { OuroButton("Done") { open = false } }
        #else
        Color.clear.frame(height: 1).ouroDialog("Secret title", isPresented: $open, description: "Only words.") {
            Text("Hidden body")
        } actions: { OuroButton("Done") { open = false } }
        #endif
    }
}

struct Confirm: View {
    @State var open = false
    @State var behind = ""
    var body: some View {
        TextField("Behind field", text: $behind)
        OuroButton("Open delete") { open = true }
        OuroButton("Behind two") { say("behind two") }
        Color.clear.frame(height: 1).ouroConfirmDialog("Delete jar?", isPresented: $open, description: "It can't come back.", confirmLabel: "Delete", tone: .destructive) { say("confirmed") }
            .onChange(of: open) { say("delete open \(open)") }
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

/// The dialog opens by itself while someone types.
struct FromField: View {
    @State var open = false
    @State var note = ""
    @State var name = ""
    var body: some View {
        OuroButton("First") { say("first") }
        TextField("Note", text: $note).onChange(of: note) { if note.hasSuffix("q") { open = true } }
        OuroButton("Last") { say("last") }
        Color.clear.frame(height: 1).ouroDialog("Sign in again", isPresented: $open, description: "It ran out.") {
            TextField("Code", text: $name)
        } actions: { OuroButton("Continue") { open = false } }
            .onChange(of: open) { say("signin open \(open) note=\(note)") }
            .onChange(of: note) { say("note=\(note)") }
    }
}

struct Selects: View {
    @State var fruit: String? = "pear"
    @State var empty: String?
    let options = [OuroSelectOption("Apple", value: "apple"), OuroSelectOption("Mango", value: "mango", disabled: true), OuroSelectOption("Pear", value: "pear"), OuroSelectOption("Quince", value: "quince")]
    var body: some View {
        OuroButton("Before") { say("before") }
        OuroSelect("Fruit", selection: $fruit, options: options).onChange(of: fruit) { say("fruit=\(fruit ?? "none")") }
        OuroSelect("Empty", selection: $empty, options: options).onChange(of: empty) { say("empty=\(empty ?? "none")") }
        OuroButton("After") { say("after") }
    }
}

struct Toggles: View {
    @State var on = false
    @State var tick = false
    @State var some = false
    var body: some View {
        OuroButton("Before") { say("before") }
        OuroSwitch("Alerts", isOn: $on).onChange(of: on) { say("alerts=\(on)") }
        OuroCheckbox("Agree", isOn: $tick).onChange(of: tick) { say("agree=\(tick)") }
        OuroCheckbox("Some", isOn: $some, indeterminate: true).onChange(of: some) { say("some=\(some)") }
        OuroSwitch("Locked", isOn: $on).disabled(true)
    }
}

struct Buttons: View {
    var body: some View {
        OuroButton("Send") { say("send") }
        OuroButton("Busy", loading: true) { say("busy") }
        OuroButton("Busy glass", variant: .glass, loading: true) { say("busy glass") }
        OuroButton("Plain", variant: .plain) { say("plain") }
        OuroButton("Off") { say("off") }.disabled(true)
        OuroButton("Last") { say("last") }
    }
}

/// A dialog inside a sheet, which is a window of its own.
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
