import SwiftUI
import UIKit

/// A field that keeps its words and its caret when the window's shape changes. The bug build loses what `-loses` names:
/// `app` quits, as Spoonjoy did when an iPhone Duo was opened in Search (#694), `words` empties the field, `caret` puts the
/// keyboard away, and `place` builds the field again with the caret at the end. Two lose the first text typed instead, not at
/// a change of shape: `first` never shows it, and `appAsTyped` quits on it.
/// Three use a field that stops taking typing (#802): `keys` keeps the caret, `caretAndKeys` loses that too, and `everything`
/// never takes any. `reach` puts the keyboard away and leaves the field in a scroll view with no height, as a sheet's was once
/// iOS had kept the keys on an iPhone Duo (#860). `sight` puts it away too, with the field below the fold of a scroll view, and `cover` with
/// a panel over the scroll view it is in.
struct TypingPage: View {
    @State private var words = ""
    @State private var made = 0
    @State private var deaf = false
    @State private var outOfReach = false
    @State private var outOfSight = false
    @State private var covered = false
    @State private var underBar = false
    @FocusState private var typing: Bool

    var body: some View {
        GeometryReader { geo in
            VStack {
                if bug, let loses, ["keys", "caretAndKeys", "everything"].contains(loses) {
                    DeafField(deaf: deaf || loses == "everything", letsGo: deaf && loses == "caretAndKeys").frame(height: 36)
                } else if outOfReach {
                    ScrollView { field }.frame(height: 0)
                } else if covered {
                    ScrollView { field }
                        .overlay { Button {} label: { Text("Loading").frame(maxWidth: .infinity, maxHeight: .infinity).background(.background) } }
                } else if underBar {
                    GeometryReader { page in
                        ScrollView {
                            Color.clear.frame(height: page.size.height - 80)
                            field
                            Color.clear.frame(height: 1000)
                        }
                        .overlay(alignment: .bottom) { Button {} label: { Text("Bar").frame(maxWidth: .infinity).frame(height: 160).background(.background) } }
                    }
                } else if outOfSight {
                    ScrollView {
                        Color.clear.frame(height: 3000)
                        field
                    }
                } else {
                    field
                }
                Spacer()
            }
            .padding(24)
            // The keyboard changes the height alone.
            .onChange(of: geo.size.width) {
                deaf = true
                if bug, typing { lose() }
            }
            .onChange(of: words) {
                guard bug, !words.isEmpty else { return }
                switch loses {
                case "first": words = ""
                case "appAsTyped": abort()
                default: break
                }
            }
        }
    }

    private var field: some View {
        TextField("Dish", text: $words)
            .textFieldStyle(.roundedBorder)
            .id(made)
            .focused($typing)
            .accessibilityIdentifier("typing.field")
    }

    private var loses: String? { UserDefaults.standard.string(forKey: "loses") }

    private func lose() {
        switch loses {
        case "app": abort()
        case "words": words = ""
        case "caret": typing = false
        case "reach":
            typing = false
            outOfReach = true
        case "sight":
            typing = false
            outOfSight = true
        case "bar":
            typing = false
            underBar = true
        case "cover":
            typing = false
            covered = true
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
