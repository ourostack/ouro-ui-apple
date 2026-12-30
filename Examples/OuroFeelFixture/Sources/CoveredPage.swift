import OuroHX
import SwiftUI

/// A field low on a page that scrolls, typed in with the keyboard up. The bug is a field of the app's own, with a box
/// drawn well past its line of text: iOS scrolls only the line clear of the keyboard. It says what it paints, as
/// `clearOfChrome` asks of such a field. The fixed build is Ouro HX's field, which scrolls its whole box clear (#765).
///
/// `-kind` picks another field: `fixed` and `search`, low on a page that doesn't make room for the keyboard; `composer`,
/// which is pinned over the keys; `button`, the bug's with a button in its box; `notes`, a page of text that runs on under
/// the keys; and `drawn`, which takes the keyboard and tells a test nothing.
struct CoveredPage: View {
    @State private var words = ""
    @FocusState private var typing: Bool
    private let kind = UserDefaults.standard.string(forKey: "kind")

    var body: some View {
        switch kind {
        case "fixed", "search":
            VStack(alignment: .leading) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                Spacer()
                if kind == "search" { SearchField().frame(height: 56) } else { TextField("Dish", text: $words).frame(height: 44) }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea(.keyboard)
        case "notes":
            VStack(alignment: .leading) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                // Feel passed a `TextEditor` here (iOS 26.5), so its frame ended above the keys.
                NotesField().frame(height: 700)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(.keyboard)
        case "drawn":
            VStack(alignment: .leading) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                DrawnField()
            }
            .padding(24)
            .ignoresSafeArea(.keyboard)
        case "composer":
            VStack(alignment: .leading) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                Spacer()
                TextField("Dish", text: $words).frame(height: 44)
            }
            .padding(.horizontal, 24)
        default: scrolling
        }
    }

    private var scrolling: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                Color.clear.frame(height: 520)
                if bug {
                    TextField("Dish", text: $words)
                        .focused($typing)
                        .accessibilityIdentifier("covered.field")
                        .padding(.top, 12)
                        .padding(.bottom, 60)
                        .padding(.horizontal, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary))
                        .overlay(alignment: .bottomTrailing) {
                            if kind == "button" { Button("Clear") { words = "" }.padding(12).accessibilityIdentifier("covered.clear") }
                        }
                        .background {
                            if typing {
                                Color.clear.accessibilityElement().accessibilityIdentifier("ouro.painted.field")
                            }
                        }
                } else {
                    OuroTextField("Dish", text: $words, description: "What you call it at home.")
                }
                Color.clear.frame(height: 360)
            }
            .padding(24)
        }
    }
}

private struct DrawnField: UIViewRepresentable {
    func makeUIView(context: Context) -> KeysView { KeysView() }
    func updateUIView(_ view: KeysView, context: Context) {}

    final class KeysView: UIView, UIKeyInput {
        private(set) var hasText = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .secondarySystemBackground
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pressed)))
        }

        required init?(coder: NSCoder) { nil }

        override var canBecomeFirstResponder: Bool { true }
        @objc private func pressed() { becomeFirstResponder() }
        func insertText(_ text: String) { hasText = true }
        func deleteBackward() { hasText = false }
    }
}

private struct NotesField: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.accessibilityIdentifier = "covered.notes"
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {}
}

private struct SearchField: UIViewRepresentable {
    func makeUIView(context: Context) -> UISearchBar { UISearchBar() }
    func updateUIView(_ view: UISearchBar, context: Context) {}
}
