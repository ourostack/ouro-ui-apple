import notify
import SwiftUI

/// An app says only what it knows. A Mac's page whose answer is held back until `bot.ouro.feel.fixture.answers` is posted.
/// The bug: `-kind no` tells its owner they can't see it, as Housesitter did (ouro-ui-apple#666), and `-kind nothing` calls
/// a list empty that hasn't loaded.
struct KnownPage: View {
    private let kind = UserDefaults.standard.string(forKey: "kind") ?? "no"
    @State private var answered = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Studio").font(.title)
                Text("Last heard from it 5 minutes ago").opacity(answered ? 0 : 1).accessibilityHidden(answered)
                if answered {
                    Text("Setting up the kitchen iMac")
                    Button("Control Studio") {}.accessibilityIdentifier("known.control")
                } else if !bug {
                    Text("Connecting…")
                } else {
                    Text(kind == "nothing" ? "Nothing here yet" : "Only the person who owns this Mac can see its screen, from their phone.")
                }
                // Long enough to scroll once they're in, so its scroll bar changes too.
                if answered { ForEach(1..<40) { Text("Message \($0)") } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .task {
            let answers = AsyncStream<Void> { stream in
                var token: Int32 = 0
                notify_register_dispatch("bot.ouro.feel.fixture.answers", &token, .main) { _ in stream.yield() }
            }
            for await _ in answers { answered = true }
        }
    }
}
