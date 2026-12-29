import SwiftUI

/// A field that keeps its words and its caret when the window's shape changes. The bug build loses what `-loses` names:
/// `app` quits, as Spoonjoy did when an iPhone Duo was opened in Search (#694), `words` empties the field, `caret` puts the
/// keyboard away, and `place` builds the field again with the caret at the end. Two lose the first text typed instead, not at
/// a change of shape: `first` never shows it, and `appAsTyped` quits on it.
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
            .onChange(of: words) {
                guard bug, !words.isEmpty else { return }
                switch UserDefaults.standard.string(forKey: "loses") {
                case "first": words = ""
                case "appAsTyped": abort()
                default: break
                }
            }
        }
    }

    private func lose() {
        switch UserDefaults.standard.string(forKey: "loses") {
        case "app": abort()
        case "words": words = ""
        case "caret": typing = false
        case "first", "appAsTyped": break
        default:
            made += 1
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                typing = true
            }
        }
    }
}
