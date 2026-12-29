import SwiftUI
import UIKit

/// A field that keeps its words and its caret when the window's shape changes. The bug build loses what `-loses` names:
/// `app` quits, as Spoonjoy did when an iPhone Duo was opened in Search (#694), `words` empties the field, `caret` puts the
/// keyboard away, and `place` builds the field again with the caret at the end. With `typed` it quits at the first letter.
/// `keys` keeps the caret and takes no more typing (#802), `caretAndKeys` loses the caret too, and
/// `everything` never takes any.
struct TypingPage: View {
    @State private var words = ""
    @State private var made = 0
    @State private var deaf = false
    @FocusState private var typing: Bool

    var body: some View {
        GeometryReader { geo in
            VStack {
                if bug, let loses, ["keys", "caretAndKeys", "everything"].contains(loses) {
                    DeafField(deaf: deaf || loses == "everything", letsGo: deaf && loses == "caretAndKeys").frame(height: 36)
                } else {
                    TextField("Dish", text: $words)
                        .textFieldStyle(.roundedBorder)
                        .id(made)
                        .focused($typing)
                        .accessibilityIdentifier("typing.field")
                }
                Spacer()
            }
            .padding(24)
            // The keyboard changes the height alone.
            .onChange(of: geo.size.width) {
                deaf = true
                if bug, typing { lose() }
            }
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

/// A field that takes the caret and, while it's `deaf`, no typing. It lets go of the caret once when `letsGo` turns true.
private struct DeafField: UIViewRepresentable {
    let deaf: Bool, letsGo: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.borderStyle = .roundedRect
        field.placeholder = "Dish"
        field.accessibilityIdentifier = "typing.field"
        field.delegate = context.coordinator
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.deaf = deaf
        guard letsGo, !context.coordinator.letGo else { return }
        context.coordinator.letGo = true
        Task { field.resignFirstResponder() }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var deaf = false, letGo = false
        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool { !deaf }
    }
}
