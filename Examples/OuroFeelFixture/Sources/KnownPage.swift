import notify
import SwiftUI

/// An app says only what it knows. A Mac's page whose answer is held back until `bot.ouro.feel.fixture.answers` is posted.
/// The bug: `-kind no` tells its owner they can't see it, as Housesitter did (ouro-ui-apple#666), and `-kind nothing` calls
/// a list empty that hasn't loaded. `-kind switch` shows a switch off that the answer turns on, and `-kind dimmed` dims a
/// button without saying why (ouro-ui-apple#813); fixed, the switch shows what was last known and the button's page says
/// that it is connecting.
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
                    if kind != "switch" { Text("Connecting…") }
                } else if kind != "switch", kind != "dimmed" {
                    Text(kind == "nothing" ? "Nothing here yet" : "Only the person who owns this Mac can see its screen, from their phone.")
                }
                if kind == "switch" { Toggle("Notifications", isOn: .constant(answered || !bug)) }
                if kind == "dimmed" { Button("Wake it up") {}.disabled(!answered) }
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
