import SwiftUI

/// A tap on Send that takes a moment to go through. The bug: a row says so above what was there, so everything under it
/// jumps down and back, as Poopalz did at 481261bb (#631). Fixed, the same words come up where nothing has to make room.
struct BriefJumpPage: View {
    @State private var sending = false

    var body: some View {
        VStack(spacing: 24) {
            Text("Pick one").font(.title)
            Button("Send") {
                sending = true
                Task {
                    try? await Task.sleep(for: .seconds(0.6))
                    sending = false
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
    }
}
