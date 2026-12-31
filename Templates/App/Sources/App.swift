import OuroHX
import OuroIdeas
import SwiftUI

@main
struct StarterApp: App {
    @State private var ideas = Ideas.board()

    var body: some Scene {
        WindowGroup { HomeScreen(ideas: ideas).ouroTheme(.pearl) }
    }
}

enum Page: Hashable { case settings, ideas }

struct HomeScreen: View {
    let ideas: Ideas
    @State private var path: [Page] = []

    var body: some View {
        NavigationStack(path: $path) {
            OuroEmptyState("Starter App", description: "Your first screen goes here.")
                .navigationTitle("Starter App")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Settings", systemImage: "gearshape") { path.append(.settings) }
                }
                .navigationDestination(for: Page.self) { page in
                    switch page {
                    case .settings: SettingsScreen(ideas: ideas) { path.append(.ideas) }
                    case .ideas: IdeasBoard(ideas).navigationBarTitleDisplayMode(.inline)
                    }
                }
        }
    }
}
