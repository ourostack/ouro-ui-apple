import SwiftUI

/// Only after a tap on Send: a card with a "Not now" button at the bottom, and a row that says it went. The bug: the card
/// sits behind the tab bar, and there is no such row, yet everything under Send jumps as if there were (#631).
struct AfterTapPage: View {
    @State private var sent = false

    var body: some View {
        TabView {
            VStack(spacing: 24) {
                Text("Pick one").font(.title)
                Button("Send") { sent = true }.accessibilityIdentifier("after.send")
                if sent { if bug { Color.clear.frame(height: 30) } else { Text("It went").frame(height: 30) } }
                Button("To all 3 pals") {}
                Button("Edit the words") {}
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if sent {
                    if bug { card.ignoresSafeArea(edges: .bottom) } else { card }
                }
            }
            .tabItem { Label("Drop", systemImage: "circle") }
            Text("Nobody yet").tabItem { Label("Pals", systemImage: "person.2") }
        }
    }

    private var card: some View {
        VStack(spacing: 12) {
            Text("Hear when a pal answers?")
            Button("Turn on") {}
            Button("Not now") {}
        }
        .padding(.top, 16)
        .padding(.bottom, bug ? 0 : 16)
        .frame(maxWidth: .infinity)
        .background(.yellow.opacity(0.3))
        .offset(y: bug ? 60 : 0)
    }
}
