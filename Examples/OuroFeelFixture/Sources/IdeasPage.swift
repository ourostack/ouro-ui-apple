import SwiftUI

/// There's a way to send an idea. Settings holds it, below the first screenful. The bug: `-kind none` has none, as Anyhoo did,
/// and `-kind buried` puts it a page further in, as Spoonjoy did.
struct IdeasPage: View {
    private static let kind = bug ? UserDefaults.standard.string(forKey: "kind") ?? "none" : "settings"

    var body: some View {
        NavigationStack {
            NavigationLink("Settings") {
                // A list, which builds its last rows only once they are near.
                List {
                    if Self.kind == "buried" { NavigationLink("About") { idea } }
                    ForEach(1..<60) { Text("Setting \($0)") }
                    if Self.kind == "settings" { idea }
                }
            }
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
