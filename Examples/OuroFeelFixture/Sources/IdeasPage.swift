import SwiftUI

/// There's a way to send an idea. Settings holds it, below the first screenful. The bug: `-kind none` has none, as Anyhoo did,
/// and `-kind buried` puts it a page further in, as Spoonjoy did.
/// `-kind covered` lays something over Settings, `-kind far` puts the control last on a page of many screens,
/// and `-at 137` puts it after that many rows of the same page.
struct IdeasPage: View {
    private static let asked = UserDefaults.standard.string(forKey: "kind")
    private static let at = UserDefaults.standard.integer(forKey: "at")
    private static let kind = asked == "covered" || asked == "far" ? asked! : bug ? asked ?? "none" : "settings"

    var body: some View {
        NavigationStack {
            NavigationLink("Settings") {
                // A list, which builds its last rows only once they are near.
                List {
                    if Self.kind == "buried" { NavigationLink("About") { idea } }
                    ForEach(1..<(Self.kind == "far" ? 400 : 60), id: \.self) { row in
                        Text("Setting \(row)")
                        if row == Self.at { idea }
                    }
                    if Self.kind == "settings" || Self.kind == "far" && Self.at == 0 { idea }
                }
            }
        }
        .overlay { if Self.kind == "covered" { Button {} label: { Color.gray.opacity(0.5) }.accessibilityLabel("Cover").ignoresSafeArea() } }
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
