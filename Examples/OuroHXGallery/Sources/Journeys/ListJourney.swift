import OuroHX
import SwiftUI

/// A journey's screen, as `-journey <name>` opens it: drawn alone, in place of the gallery.
enum GalleryJourney: String {
    case list

    /// The journey `-journey <name>` names, or nil.
    init?(named name: String) { self.init(rawValue: name.lowercased()) }

    /// The size core's journey lays its screen out at, in points.
    var size: CGSize {
        switch self {
        case .list: CGSize(width: 390, height: 600)
        }
    }

    @MainActor var screen: some View {
        switch self {
        case .list: ListJourneyScreen()
        }
    }
}

/// A journey's screen in a frame of the journey's size at the top-left of the safe area, as core's same-screen rule
/// lays a native kit's screen out. Behind it, `JourneyFrame` says where the frame is, so a UI test measures every box
/// from the screen's top-left corner.
struct GalleryJourneyScreen: View {
    let journey: GalleryJourney
    @Environment(\.ouroColors) private var colors

    var body: some View {
        journey.screen
            .frame(width: journey.size.width, height: journey.size.height, alignment: .topLeading)
            .background { GeometryReader { JourneyFrame(frame: $0.frame(in: .global)) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(colors.background.ignoresSafeArea())
            .foregroundStyle(colors.foreground)
    }
}

/// Where the journey's screen is, in the points XCUITest's frames use: "0.0 62.0 390.0 600.0", its x, y, width and
/// height, as an element the UI test reads, as `FoldProbe` reports the fold. Its identifier starts `gallery.`, so the
/// reading leaves it out, as it leaves out the gallery's other chrome.
private struct JourneyFrame: View {
    let frame: CGRect

    var body: some View {
        Text(verbatim: "\(frame.minX) \(frame.minY) \(frame.width) \(frame.height)").font(.caption2).opacity(0.01)
            .accessibilityIdentifier("gallery.journey.frame")
    }
}

/// Core's list journey (`standard/hx/journeys/list.journey.json`): a page header titled Recipes with a New recipe
/// button, and an item group labelled This week with three recipes, each a pressable row. New recipe adds Untitled
/// recipe at the end of the list, and focus stays on the button.
struct ListJourneyScreen: View {
    struct Recipe: Identifiable {
        let id = UUID()
        let title: String
        let description: String?
    }

    @State private var recipes = [
        Recipe(title: "Braised short ribs", description: "3 hours"),
        Recipe(title: "Lemon orzo", description: "25 minutes"),
        Recipe(title: "Miso soup", description: "15 minutes"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            OuroPageHeader("Recipes") {
                OuroButton("New recipe") { recipes.append(Recipe(title: "Untitled recipe", description: nil)) }
            }
            OuroItemGroup("This week") {
                ForEach(recipes) { recipe in
                    // The journey presses no row; each still has a press handler, so it is one button.
                    OuroItem(recipe.title, description: recipe.description, onPress: {})
                }
            }
        }
        .padding(16)
    }
}
