import SwiftUI

/// The system's own menu, whose animations iOS 27 never ends while it is open (#640).
struct MenuPage: View {
    @State private var picked = "none"

    var body: some View {
        NavigationStack {
            List { Text("picked: \(picked)").accessibilityIdentifier("menu.picked") }
                .navigationTitle("Kitchen")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Options", systemImage: "ellipsis") {
                            Button("Chefs", systemImage: "person.2") { picked = "Chefs" }
                            Button("Imports", systemImage: "tray") { picked = "Imports" }
                        }
                        .accessibilityIdentifier("menu.open")
                    }
                }
        }
    }
}
