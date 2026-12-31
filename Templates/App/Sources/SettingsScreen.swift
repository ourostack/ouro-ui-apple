import OuroHX
import OuroIdeas
import SwiftUI

struct SettingsScreen: View {
    let ideas: Ideas
    let openIdeas: @MainActor () -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            IdeasRow(ideas, openBoard: openIdeas)
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        // An answer takes minutes, so the row looks for news each time this page is in front.
        .task(id: scenePhase) { if scenePhase == .active { await ideas.refresh() } }
    }
}
