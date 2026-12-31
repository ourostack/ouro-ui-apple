import MapKit
import SwiftUI

/// There's a way to send an idea. Settings holds it, below the first screenful. The bug: `-kind none` has none, as Anyhoo did,
/// and `-kind buried` puts it a page further in, as Spoonjoy did.
/// `-kind covered` lays something over Settings, `-kind far` puts the control last on a page of many screens,
/// and `-at 137` puts it after that many rows of the same page.
/// `-kind wheel`, `map` and `words` put something that takes a drag for itself where a drag down the page would start.
/// `-kind short` is a page that fits, and `sheet-short`, `sheet-long` and `sheet` open Settings as a half-height sheet that grows:
/// of these only `sheet` has the control.
struct IdeasPage: View {
    private static let asked = UserDefaults.standard.string(forKey: "kind")
    private static let at = UserDefaults.standard.integer(forKey: "at")
    private static let plain: Set = ["covered", "far", "wheel", "map", "words", "short", "sheet-short", "sheet-long", "sheet"]
    private static let kind = asked.map(plain.contains) == true ? asked! : bug ? asked ?? "none" : "settings"
    private static let rows = switch kind {
    case "far": 400
    case "short", "sheet-short": 5
    default: 60
    }
    private static let ends: Set = ["settings", "wheel", "map", "words", "sheet"]

    @State private var sheet = false
    @State private var size = 5

    var body: some View {
        NavigationStack {
            if Self.kind.hasPrefix("sheet") {
                Button("Settings") { sheet = true }
            } else {
                NavigationLink("Settings") { settings }
            }
        }
        .sheet(isPresented: $sheet) { settings.presentationDetents([.medium, .large]) }
        .overlay { if Self.kind == "covered" { Button {} label: { Color.gray.opacity(0.5) }.accessibilityLabel("Cover").ignoresSafeArea() } }
    }

    // A list, which builds its last rows only once they are near.
    private var settings: some View {
        List {
            if Self.kind == "buried" { NavigationLink("About") { idea } }
            ForEach(1..<Self.rows, id: \.self) { row in
                Text("Setting \(row)")
                if row == Self.at { idea }
                if row == 8 { taker }
            }
            if Self.ends.contains(Self.kind) || Self.kind == "far" && Self.at == 0 { idea }
        }
    }

    @ViewBuilder private var taker: some View {
        switch Self.kind {
        case "wheel":
            Picker("Size", selection: $size) { ForEach(1..<30, id: \.self) { Text("Size \($0)") } }.pickerStyle(.wheel)
        case "map":
            Map().frame(height: 220).listRowInsets(EdgeInsets())
        case "words":
            ScrollView { ForEach(1..<40, id: \.self) { Text("Line \($0)").frame(maxWidth: .infinity) } }.frame(height: 220).listRowInsets(EdgeInsets())
        default: EmptyView()
        }
    }

    private var idea: some View {
        Button {} label: {
            VStack {
                Text("Got an idea?")
                Text("There's an answer")
            }
        }
    }
}
