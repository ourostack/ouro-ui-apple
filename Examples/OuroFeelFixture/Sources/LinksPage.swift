import SwiftUI

/// Two links in a line of small print. The bug: one's address is put in from a variable, which SwiftUI never fills in inside a
/// link, so a tap does nothing. It is Poopalz's "How we handle your data" at 5434fa5 (#525).
struct LinksPage: View {
    private let address = "https://example.com/privacy"

    var body: some View {
        VStack(spacing: 40) {
            Text("Small print").font(.title).accessibilityIdentifier("links.title")
            if bug {
                Text("Your log is private. [How we handle your data](\(address))")
            } else {
                Text("Your log is private. [How we handle your data](https://example.com/privacy)")
            }
            Link("Get help", destination: URL(string: "https://example.com/help")!)
        }
        .padding(28)
    }
}
