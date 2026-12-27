import SwiftUI

/// A Search tab that turns into its field once it's chosen, as Spoonjoy's does, so its button leaves the tab bar.
/// iOS puts it last on the bar, wherever it's declared. `-keyboard 1` also brings the keyboard up at once.
struct SearchTabPage: View {
    @State private var query = ""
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
            List(1..<31) { Text("\(name) \($0)") }.navigationTitle(name)
        }
    }
}
