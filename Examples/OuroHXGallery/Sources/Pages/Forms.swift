import OuroHX
import SwiftUI

final class FormsGalleryPage: GalleryComponentPage {
    override class var page: String { "forms" }
    override class var title: String { "Forms" }
    override class var aliases: [String] { ["field", "switch", "select"] }
    @MainActor override class var content: AnyView { AnyView(FormsPage()) }
}

struct FormsPage: View {
    enum Course: String { case starter, main, dessert }
    @State private var backups = true
    @State private var wifi = false
    @State private var course: Course?
    @State private var diet = "vegetarian"
    @State private var servings = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OuroSwitch("Nightly backups", isOn: $backups, description: "At 2 a.m.")
            OuroSwitch("Wi-Fi", isOn: $wifi, error: wifi ? nil : "Turn on Wi-Fi to sync.", required: true)
            OuroSwitch("Archived", isOn: .constant(true)).disabled(true)
            OuroSelect("Course", selection: $course, placeholder: "Choose a course", description: "Where it sits on the menu.", options: [
                OuroSelectOption("Starter", value: Course.starter),
                OuroSelectOption("Main", value: Course.main),
                OuroSelectOption("Dessert", value: Course.dessert, disabled: true),
            ])
            OuroSelect("Diet", selection: $diet, error: "Pick the closest match.", options: [
                OuroSelectOption("Vegetarian", value: "vegetarian"),
                OuroSelectOption("Vegan", value: "vegan"),
            ])
            // UIKit's native Stepper draws 32-point buttons, under the 44-point touch target the gallery proves, so
            // OuroField wraps 44-point OuroButtons here instead.
            OuroField("Servings", description: "How many people it feeds.", required: true) {
                HStack(spacing: 12) {
                    Text("\(servings)")
                        .font(.body.monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    OuroButton(name: "Decrease servings", variant: .outline, size: .sm) { servings = max(1, servings - 1) } label: {
                        Image(systemName: "minus")
                    }
                    OuroButton(name: "Increase servings", variant: .outline, size: .sm) { servings = min(24, servings + 1) } label: {
                        Image(systemName: "plus")
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }
}
