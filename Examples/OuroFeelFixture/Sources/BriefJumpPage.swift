import SwiftUI

/// A tap on Send that takes a moment to go through. The bug: a row says so above what was there, so everything under it
/// jumps down and back, as Poopalz did at 481261bb (#631). Fixed, the same words come up where nothing has to make room.
///
/// `springs` animates it and takes the row away before it has come to rest, so nothing under it is ever seen at its own size
/// out of place.
///
/// `covers` slides a page over it as it goes through, which takes everything under it from VoiceOver at once (Poopalz's loo).
/// `behind` waits for that page to land before anything jumps, so nobody sees it. `kept` has the page there all along, at no
/// opacity, and fades it in.
struct BriefJumpPage: View {
    var springs = false
    var covers = false
    var behind = false
    var kept = false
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
            if covered || kept {
                Text("Dropped").frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
                    .opacity(covered ? 1 : 0).allowsHitTesting(covered)
                    .transition(.move(edge: .bottom))
            }
        }
    }
}
