import SwiftUI

/// A field that keeps its words and its caret when the window's shape changes. The bug build loses what `-loses` names:
/// `app` quits, as Spoonjoy did when an iPhone Duo was opened in Search (#694), `words` empties the field, `caret` puts the
/// keyboard away, and `place` builds the field again with the caret at the end. With `typed` it quits at the first letter.
struct TypingPage: View {
    @State private var words = ""
    @State private var made = 0
    @FocusState private var typing: Bool

    var body: some View {
        GeometryReader { geo in
            VStack {
                TextField("Dish", text: $words)
                    .textFieldStyle(.roundedBorder)
                    .id(made)
                    .focused($typing)
                    .accessibilityIdentifier("typing.field")
                Spacer()
            }
            .padding(24)
            // The keyboard changes the height alone.
            .onChange(of: geo.size.width) { if bug, typing { lose() } }
            .onChange(of: words) { if bug, loses == "typed" { abort() } }
        }
    }

    private var loses: String? { UserDefaults.standard.string(forKey: "loses") }

    private func lose() {
        switch loses {
        case "typed": break
        case "app": abort()
        case "words": words = ""
        case "caret": typing = false
        default:
            made += 1
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                typing = true
            }
        }
    }
}
