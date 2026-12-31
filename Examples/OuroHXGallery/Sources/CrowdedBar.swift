#if os(iOS)
import SwiftUI

/// `-crowdedBar 1`: more bar buttons than an iPhone Duo folded shut has room for, so iOS moves the last ones into its More
/// menu, which FeelMenuTests opens.
struct CrowdedBar: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "crowdedBar") }
    @State private var pressed = "none"
    /// How many times the app went to the background.
    @State private var left = 0
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView {
            Tab("Kitchen", systemImage: "house") {
                NavigationStack {
                    List {
                        Text("Pressed: \(pressed)").accessibilityIdentifier("bar.pressed")
                        Text("Left: \(left)").accessibilityIdentifier("bar.left")
                    }
                        .navigationTitle("Kitchen")
                        .toolbar {
                            ToolbarItemGroup(placement: .topBarTrailing) {
                                ForEach(1..<9) { number in
                                    Button("Button \(number)", systemImage: "\(number).circle") { pressed = "Button \(number)" }
                                }
                            }
                        }
                }
            }
            Tab("Recipes", systemImage: "book") { Text("Recipes") }
        }
        .onChange(of: phase) { if phase == .background { left += 1 } }
    }
}
#endif
