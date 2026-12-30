import notify
import OuroHX
import SwiftUI

/// An app says only what it knows. A Mac's page whose answer is held back until `bot.ouro.feel.fixture.answers` is posted.
/// The bug: `-kind no` tells its owner they can't see it, as Housesitter did (ouro-ui-apple#666), and `-kind nothing` calls
/// a list empty that hasn't loaded. `-kind switch` shows a switch off that the answer turns on, and `-kind dimmed` dims a
/// button without saying why (ouro-ui-apple#813); fixed, the switch shows what was last known and the button's page says
/// that it is connecting. `-kind favorite` marks something as not a favorite until the answer says it is, and `-kind tabs`
/// opens on a tab the answer moves away from; fixed, another tab only joins them. `-kind checking` does so with a tab whose name sounds like waiting. `-kind spinner` dims a button that holds a
/// spinner, `-kind arrives` shows a row whose spinner gives way to its answer, and `-kind bar` one under a progress bar: it is about something else in the bug build, and loading when fixed.
/// `-kind wheel`, `-kind nameless` and `-kind date` show a pick that the answer changes; fixed, it is what was last known.
struct KnownPage: View {
    private let kind = UserDefaults.standard.string(forKey: "kind") ?? "no"
    @State private var answered = false
    private var saysNothing: Bool { !["no", "nothing", "dimmed"].contains(kind) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Studio").font(.title)
                Text("Last heard from it 5 minutes ago").opacity(answered ? 0 : 1).accessibilityHidden(answered)
                if answered {
                    Text("Setting up the kitchen iMac")
                    Button("Control Studio") {}.accessibilityIdentifier("known.control")
                } else if !bug {
                    if !saysNothing { Text("Connecting…") }
                } else if !saysNothing, kind != "dimmed" {
                    Text(kind == "nothing" ? "Nothing here yet" : "Only the person who owns this Mac can see its screen, from their phone.")
                }
                if kind == "switch" { Toggle("Notifications", isOn: .constant(answered || !bug)) }
                if kind == "dimmed" { Button("Wake it up") {}.disabled(!answered) }
                if kind == "spinner" {
                    Button { } label: { HStack { if !answered { ProgressView() }; Text("Wake it up") } }.disabled(!answered)
                }
                if kind == "arrives" {
                    Button { } label: { HStack { Text("Kitchen"); if answered { Text("Up") } else { ProgressView() } } }
                }
                if kind == "bar" {
                    if bug || !answered { ProgressView(bug ? "Storage used" : "Loading…", value: 0.4) }
                    Button("Wake it up") {}.disabled(!answered)
                }
                if kind == "wheel" || kind == "nameless" {
                    Picker(kind == "wheel" ? "Alarm" : "", selection: .constant(answered || !bug ? 1 : 0)) {
                        Text("Off").tag(0)
                        Text("On").tag(1)
                    }
                    .pickerStyle(.wheel)
                }
                if kind == "date" {
                    DatePicker("Next visit", selection: .constant(Date(timeIntervalSince1970: answered || !bug ? 1_800_000_000 : 1_790_000_000)), displayedComponents: .date)
                        .datePickerStyle(.compact)
                }
                if kind == "favorite" { Button("Favorite") {}.accessibilityAddTraits(answered || !bug ? .isSelected : []) }
                if kind == "tabs" {
                    OuroTabs("Mail", selection: .constant(answered && bug ? 1 : 0),
                             tabs: ["Inbox", "Sent", "Later"].prefix(answered ? 3 : 2).enumerated().map { OuroTab($1, value: $0) }) { _ in EmptyView() }
                }
                if kind == "checking" {
                    OuroTabs("Accounts", selection: .constant(answered && bug ? 1 : 0), tabs: [OuroTab("Checking", value: 0), OuroTab("Savings", value: 1)]) { _ in EmptyView() }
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
