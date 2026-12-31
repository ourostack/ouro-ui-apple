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
        case "notes": NotesPage().ignoresSafeArea()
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
            // A view that takes keys is a text view to a test, unless it is out of the tree.
            accessibilityElementsHidden = true
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pressed)))
        }

        required init?(coder: NSCoder) { nil }

        override var canBecomeFirstResponder: Bool { true }
        @objc private func pressed() { becomeFirstResponder() }
        func insertText(_ text: String) { hasText = true }
        func deleteBackward() { hasText = false }
    }
}

/// UIKit's own page, over the whole screen: in a SwiftUI page the text always ended at the keys (iOS 26.5), whether it was a
/// `TextEditor` or a `UITextView`, and whether or not the page ignored the keyboard.
private struct NotesPage: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Opener { Opener() }
    func updateUIViewController(_ controller: Opener, context: Context) {}

    final class Opener: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard presentedViewController == nil else { return }
            let notes = Notes()
            notes.modalPresentationStyle = .fullScreen
            present(notes, animated: false)
        }
    }

    final class Notes: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .systemBackground
            let heading = UILabel(), text = UITextView()
            heading.text = "Add a dish"
            heading.font = .preferredFont(forTextStyle: .headline)
            heading.accessibilityIdentifier = "covered.heading"
            text.accessibilityIdentifier = "covered.notes"
            for part in [heading, text] {
                part.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(part)
            }
            let page = view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                heading.topAnchor.constraint(equalTo: page.topAnchor, constant: 24),
                heading.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 24),
                text.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
                text.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 24),
                text.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -24),
                text.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }
    }
}

private struct SearchField: UIViewRepresentable {
    func makeUIView(context: Context) -> UISearchBar { UISearchBar() }
    func updateUIView(_ view: UISearchBar, context: Context) {}
}
