import MapKit
import SwiftUI

/// There's a way to send an idea. Settings holds it, below the first screenful. The bug: `-kind none` has none, as Anyhoo did,
/// and `-kind buried` puts it a page further in, as Spoonjoy did.
/// `-kind covered` lays something over Settings, `-kind far` puts the control last on a page of many screens,
/// and `-at 137` puts it after that many rows of the same page.
/// `-kind wheel`, `map` and `words` put something that takes a drag for itself where a drag down the page would start.
/// `-kind short` is a page that fits, and `sheet-short`, `sheet-long` and `sheet` open Settings as a half-height sheet that grows:
/// of these only `sheet` has the control.
/// `-kind box-high`, `box-fourth` and `box-small` put it last in a list that scrolls inside the page: one that a long page leaves
/// behind, the last of four, and one 80 points tall. `box-twins` has it in the first of two boxes that begin alike, and in
/// `box-88`, `box-foot` and `box-gap` a row, or the gap after one, ends right at the box's foot. `box-tall` has rows
/// of 120 points with their words at the top, `box-disks` rows that say a number and a percentage as a scroll bar does, and
/// `box-apart` a gap so wide that no second row shows. `fits` has a small box with nothing more in it, `swatches` and `icons` a row of pictures
/// with names, and none of these has the control.
struct IdeasPage: View {
    private static let asked = UserDefaults.standard.string(forKey: "kind")
    private static let at = UserDefaults.standard.integer(forKey: "at")
    private static let plain: Set = ["covered", "far", "wheel", "map", "words", "short", "sheet-short", "sheet-long", "sheet",
                                             "box-high", "box-fourth", "box-small", "box-twins", "box-88", "box-foot", "box-gap", "box-tall", "box-disks", "box-apart", "fits", "swatches", "icons"]
    private static let kind = asked.map(plain.contains) == true ? asked! : bug ? asked ?? "none" : "settings"
    private static let rows = switch kind {
    case "far": 400
    case "short", "sheet-short", "box-small", "fits", "swatches": 5
    case "box-twins": 14 // Ends with the second box still on screen.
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
    @ViewBuilder private var settings: some View {
        if Self.kind == "box-fourth" {
            VStack(spacing: 8) { ForEach(1..<5, id: \.self) { box(130, "Box \($0)", last: $0 == 4) } }
        } else {
            page
        }
    }

    private func box(_ height: CGFloat, _ name: String, last: Bool, row: CGFloat = 36, gap: CGFloat? = nil, words: Alignment = .center) -> some View {
        ScrollView {
            LazyVStack(spacing: gap) {
                ForEach(1..<40, id: \.self) { Text("\(name), line \($0)").frame(maxWidth: .infinity, minHeight: row, alignment: words) }
                if last { idea }
            }
        }
        .frame(height: height)
    }

    private var page: some View {
        List {
            if Self.kind == "buried" { NavigationLink("About") { idea } }
            ForEach(1..<Self.rows, id: \.self) { row in
                Text("Setting \(row)")
                if row == Self.at { idea }
                if row == 8 { taker }
                if row == 3 { boxed }
                if row == 9, Self.kind == "box-twins" { box(220, "Box", last: false) }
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

    @ViewBuilder private var boxed: some View {
        switch Self.kind {
        case "box-high": box(220, "Box", last: true)
        case "box-twins": box(220, "Box", last: true)
        case "box-88": box(88, "Box", last: true, row: 44, gap: 0)
        case "box-foot": box(200, "Box", last: true, row: 44, gap: 8)
        case "box-gap": box(204, "Box", last: true, row: 44, gap: 8)
        case "box-small": box(80, "Box", last: true)
        case "box-tall": box(240, "Box", last: true, row: 120, gap: 0, words: .top)
        case "box-apart": box(88, "Box", last: true, row: 44, gap: 60)
        case "box-disks":
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(1..<40, id: \.self) { disk in
                        Text("Disk \(disk)").frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityElement(children: .ignore).accessibilityLabel("Disk \(disk)").accessibilityValue("80%")
                    }
                    idea
                }
            }.frame(height: 88)
        case "swatches", "icons":
            let size: CGFloat = Self.kind == "icons" ? 60 : 48
            ScrollView(.horizontal) {
                HStack(spacing: 40) {
                    ForEach(["Sand", "Moss", "Dusk"], id: \.self) { name in
                        VStack(spacing: 4) {
                            Image(systemName: "circle.fill").resizable().frame(width: size, height: size).accessibilityLabel("\(name) swatch")
                            Text(name).font(.caption)
                        }
                    }
                }
            }.frame(height: size == 60 ? 112 : 80)
        case "fits": ScrollView { Text("All of it") }.frame(height: 80)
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
