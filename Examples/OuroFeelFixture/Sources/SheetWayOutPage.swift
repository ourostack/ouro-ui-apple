import SwiftUI

/// A sheet at full height. The bug: nothing on it says how to leave, as Poopalz's send sheet at 7553f224. `-way grabber`
/// shows iOS's grabber in place of the Close button, and `-way cover` opens a full-screen cover, which is no sheet.
struct SheetWayOutPage: View {
    @State private var open = false
    private let way = UserDefaults.standard.string(forKey: "way") ?? "close"

    var body: some View {
        let shown = Button("Send") { open = true }.accessibilityIdentifier("wayout.open")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        if way == "cover" {
            shown.fullScreenCover(isPresented: $open) { content }
        } else {
            shown.sheet(isPresented: $open) {
                content.presentationDetents(way == "grabber" ? [.medium, .large] : [.large])
                    .presentationDragIndicator(way == "grabber" && !bug ? .visible : .hidden)
            }
        }
    }

    private var content: some View {
        VStack(spacing: 20) {
            Text("Who gets it?").font(.headline)
            if way == "close", !bug { Button("Close") { open = false } }
            Button("Send it") {}.accessibilityIdentifier("wayout.send")
        }
        .padding(28)
    }
}
