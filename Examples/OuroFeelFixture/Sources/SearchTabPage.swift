import SwiftUI

/// A Search tab that turns into its field once it's chosen, as Spoonjoy's does, so its button leaves the tab bar.
/// iOS 26 puts it last on the bar, wherever it's declared. `-keyboard 1` also brings the keyboard up at once.
/// A page's first row says when its last row has been on screen.
struct SearchTabPage: View {
    @State private var query = ""
    @State private var read: Set<String> = []
    private let keyboard = UserDefaults.standard.bool(forKey: "keyboard")
    var body: some View {
        if #available(iOS 26.0, *) {
            tabs.tabViewSearchActivation(keyboard ? .searchTabSelection : .automatic)
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            Tab("Kitchen", systemImage: "house") { list("Kitchen") }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                list("Found").searchable(text: $query)
            }
            Tab("Recipes", systemImage: "book") { list("Recipes") }
        }
    }

    private func list(_ name: String) -> some View {
        NavigationStack {
            List(1..<21) { row in
                Text("\(name) \(row)\(row == 1 && read.contains(name) ? ", read to the end" : "")")
                    .onScrollVisibilityChange { if $0, row == 20 { read.insert(name) } }
            }
            .navigationTitle(name)
        }
    }
}
