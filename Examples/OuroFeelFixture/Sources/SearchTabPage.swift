import SwiftUI

/// A Search tab that turns into its field once it's chosen, with the keyboard up, as Spoonjoy's does, so its button leaves
/// the tab bar. iOS 26 puts it last on the bar, wherever it's declared. Its first row says when its last has been on screen.
struct SearchTabPage: View {
    @State private var query = ""
    @State private var read = false
    var body: some View {
        if #available(iOS 26.0, *) {
            tabs.tabViewSearchActivation(.searchTabSelection)
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            Tab("Kitchen", systemImage: "house") { Text("Kitchen") }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                NavigationStack {
                    List(1..<21) { row in
                        Text("Found \(row)\(row == 1 && read ? ", read to the end" : "")")
                            .onScrollVisibilityChange { if $0, row == 20 { read = true } }
                    }
                    .navigationTitle("Found")
                    .searchable(text: $query)
                }
            }
            Tab("Recipes", systemImage: "book") { Text("Recipes") }
        }
    }
}
