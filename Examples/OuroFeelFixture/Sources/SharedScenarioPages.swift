import OuroFeelCore
import OuroFeelRecorder
import OuroHX
import SwiftUI

/// The shared spec's `history-prepend`: 200 older messages arrive above a reader who is up in a 200-message
/// conversation, with the words the web driver's page has. The bug is a plain scroll view, which keeps its distance from
/// the top, so the reader's message goes down by the height of all that came.
struct HistoryPrependPage: View {
    @State private var messages = FeelMessage.conversation(seed: 1, count: 200, first: 200)

    var body: some View {
        ScrollViewReader { page in
            VStack(spacing: 0) {
                HStack {
                    Button("Go up") { page.scrollTo("m206", anchor: .top) }
                    Spacer()
                    Button("Load older") { messages = FeelMessage.conversation(seed: 1, count: 200) + messages }
                }
                .padding()
                Group {
                    if bug { ScrollView { VStack(spacing: 0) { rows }.padding(.horizontal, 16) } } else { OuroMessageList("Conversation") { rows } }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("history.list")
            }
        }
    }

    private var rows: some View {
        ForEach(messages) { message in
            OuroMessage(role: message.isFromUser ? .user : .assistant, name: message.name, time: message.time) { Text(verbatim: message.text) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(message.id)
        }
    }
}

/// The shared spec's `launch-cold`: a frame first, then rows, then what an app may still mark after them. `-bug 1` never marks its first row.
struct LaunchPage: View {
    @State private var messages: [FeelMessage] = []

    var body: some View {
        List {
            ForEach(messages) { message in
                if message.id == "m0", !bug { Text(verbatim: message.text).feelMark(.firstRow) } else { Text(verbatim: message.text) }
            }
        }
        .overlay { if messages.isEmpty { ProgressView() } }
        .feelMark(.firstFrame)
        .feelMark(.firstLayout)
        .task {
            try? await Task.sleep(for: .seconds(0.3))
            FeelLaunch.mark(FeelMark(rawValue: "fixture.rowsGiven"))
            messages = FeelMessage.conversation(seed: 1, count: 20)
            // Well after the row is drawn, even on a slow Mac.
            try? await Task.sleep(for: .seconds(2))
            FeelLaunch.mark(.authReturn)
            try? await Task.sleep(for: .seconds(0.5))
            FeelLaunch.mark(FeelMark(rawValue: "fixture.synced"))
        }
    }
}
