import SwiftUI

/// A tap on Send that takes a moment to go through. The bug: a row says so above what was there, so everything under it
/// jumps down and back, as Poopalz did at 481261bb (#631). Fixed, the same words come up where nothing has to make room.
///
/// `springs` animates it and takes the row away before it has come to rest, so nothing under it is ever seen at its own size
/// out of place.
///
/// `covers` slides a page over it as it goes through, which takes everything under it from VoiceOver at once (Poopalz's loo).
/// `behind` waits for that page to land before anything jumps, so nobody sees it. `kept` has the page there all along, at no
/// opacity, and fades it in. `plain` leaves what's under it with VoiceOver. `uikit` has a UIKit page there all along, faded in.
struct BriefJumpPage: View {
    var springs = false
    var covers = false
    var behind = false
    var kept = false
    var plain = false
    var uikit = false
    @State private var sending = false
    @State private var covered = false

    var body: some View {
        VStack(spacing: 24) {
            Text("Pick one").font(.title)
            Button("Send") {
                if !behind { withAnimation(springs ? .smooth(duration: 0.5) : nil) { sending = true } }
                if covers { withAnimation(.smooth(duration: 0.5).delay(0.3)) { covered = true } }
                Task {
                    if behind {
                        try? await Task.sleep(for: .seconds(2))
                        sending = true
                    }
                    try? await Task.sleep(for: .seconds(springs ? 0.25 : 0.6))
                    withAnimation(springs ? .smooth(duration: 0.5) : nil) { sending = false }
                }
            }
            .accessibilityIdentifier("brief.send")
            if bug, sending { Text("On its way") }
            Button("To all") {}
            Button("Edit the words") {}
            Spacer()
        }
        .padding()
        .overlay(alignment: .bottom) { if !bug, sending { Text("On its way").padding() } }
        .overlay {
            if uikit {
                Curtain(drawn: covered).ignoresSafeArea().allowsHitTesting(covered)
            } else if covered || kept {
                Text("Dropped").frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
                    .accessibilityElement(children: .contain).accessibilityAddTraits(plain ? [] : .isModal)
                    .opacity(covered ? 1 : 0).allowsHitTesting(covered)
                    .transition(.move(edge: .bottom))
            }
        }
    }
}

/// A UIKit page that is always there, at no opacity until it is drawn.
private struct Curtain: UIViewRepresentable {
    var drawn: Bool
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .systemBackground
        view.accessibilityViewIsModal = true
        view.alpha = 0
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        guard drawn, view.alpha == 0 else { return }
        UIView.animate(withDuration: 0.5, delay: 0.3) { view.alpha = 1 }
    }
}

/// A tap that asks first: for a second, a page over this one has a button of its own by the same name as one here. Nothing here moves.
struct BriefAskPage: View {
    /// The question's button is partly over the page's one.
    var near = false
    @State private var asking = false
    var body: some View {
        VStack(spacing: 24) {
            Text("Pick one").font(.title)
            Button("Send") {
                asking = true
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    asking = false
                }
            }
            .accessibilityIdentifier("brief.send")
            Button("To all") {}.frame(height: near ? 80 : nil)
            Button("Edit the words") {}
            Spacer()
        }
        .padding()
        .overlay {
            if asking {
                VStack {
                    Text("Who gets it?")
                    Button("To all") {}.frame(height: near ? 80 : nil)
                }
                .frame(maxHeight: .infinity, alignment: near ? .top : .bottom)
                .padding(near ? 130 : 60)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            }
        }
    }
}

/// A tap that puts the next page's words in the labels that are already there.
struct BriefWordsPage: View {
    /// What the labels say after the tap.
    var after = ["Dropped", "Your pals know", "See it", "Done"]
    @State private var sent = false
    var body: some View {
        VStack(spacing: 24) {
            Button("Send") { sent = true }.accessibilityIdentifier("brief.send")
            Labels(words: sent ? after : ["Pick one", "To all", "Edit the words", "Add a note"]).fixedSize()
            Spacer()
        }
        .padding()
    }

    private struct Labels: UIViewRepresentable {
        var words: [String]
        func makeUIView(context: Context) -> UIStackView {
            let stack = UIStackView(arrangedSubviews: words.map { _ in UILabel() })
            stack.axis = .vertical
            stack.spacing = 24
            // Kept when a label is emptied.
            for view in stack.arrangedSubviews {
                view.heightAnchor.constraint(equalToConstant: 24).isActive = true
                view.widthAnchor.constraint(equalToConstant: 200).isActive = true
            }
            return stack
        }
        func updateUIView(_ stack: UIStackView, context: Context) {
            for (view, words) in zip(stack.arrangedSubviews, words) { (view as? UILabel)?.text = words }
        }
    }
}
