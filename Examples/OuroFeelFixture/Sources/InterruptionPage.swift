import SwiftUI

/// Movements told to go somewhere else halfway. Fixed: a drawer, a panel that comes and goes, and a counter that steps
/// on carry on from where they are drawn. The bugs (`-bug 1`): the drawer goes back with no animation, the card's
/// UIKit animation starts over from the end it had not reached, and the counter stops dead before it sets off again.
struct InterruptionPage: View {
    @State private var open = false
    @State private var shown = false
    @State private var flipped = false
    @State private var step = 0

    var body: some View {
        GeometryReader { page in
            let far = page.size.width - 140
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("Drawer") { withAnimation(open && bug ? nil : .spring(duration: 0.6)) { open.toggle() } }
                    Button("Panel") { withAnimation(.spring(duration: 0.6)) { shown.toggle() } }
                    Button("Card") { flipped.toggle() }
                    Button("Step") { step += 1 }
                }
                .buttonStyle(.borderedProminent)
                card("drawer").offset(x: open ? far : 0)
                ZStack {
                    if shown { card("panel").transition(.move(edge: .leading)) }
                }
                .frame(width: 120, height: 80)
                Slider(x: flipped ? far : 0, name: "card", restarts: bug).frame(height: 80)
                Slider(x: far * [0, 0.5, 1, 0.5][step % 4], name: "stepper", stops: bug).frame(height: 80)
                // Only there while the drawer goes back or is back, and leaves it to it.
                if !open { Button("Shut") {} }
            }
            .padding(10)
        }
    }

    private func card(_ name: String) -> some View {
        Text(name.capitalized).frame(width: 120, height: 80).background(.orange, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .combine).accessibilityIdentifier("interruption.\(name)")
    }
}

/// A UIKit label that slides to `x`.
private struct Slider: UIViewRepresentable {
    var x: Double, name: String
    /// Takes the running animation off, so the next starts from the end the last one never reached.
    var restarts = false
    /// Stops where it is and sets off again from standing.
    var stops = false

    func makeUIView(context: Context) -> UIView {
        let label = UILabel(frame: CGRect(x: x, y: 0, width: 120, height: 80))
        (label.text, label.backgroundColor, label.accessibilityIdentifier) = (name.capitalized, .systemTeal, "interruption.\(name)")
        let view = UIView()
        view.addSubview(label)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard let label = view.subviews.first, label.frame.minX != x else { return }
        if restarts { label.layer.removeAllAnimations() }
        var options = UIView.AnimationOptions.curveLinear
        if stops, label.layer.animationKeys() != nil, let shown = label.layer.presentation() {
            label.frame.origin.x = shown.frame.minX
            label.layer.removeAllAnimations()
            options = .curveEaseInOut
        }
        UIView.animate(withDuration: options == .curveLinear ? 0.4 : 0.8, delay: 0, options: options) { label.frame.origin.x = x }
    }
}
