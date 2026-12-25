import OuroHX
import SwiftUI

/// A long chat in a sheet, as Housesitter's: the messages arrive a second after it opens, and the newest is taller than
/// the screen. `-cached 120` has messages from the start, as a chat that kept them does, and `-find 119` opens on that
/// one, as a tapped notification does. `-typing 1` has the keyboard up first, and `-blank 1` rests the faulty list past its last message. The bug is Ouro HX 1.18's list (Ari's recording, 2026-12-24).
struct ChatPage: View {
    @State private var open = false
    @State private var before = ""
    @FocusState private var typing: Bool

    var body: some View {
        TextField("Search", text: $before).textFieldStyle(.roundedBorder).focused($typing).padding()
            .task {
                typing = UserDefaults.standard.bool(forKey: "typing")
                try? await Task.sleep(for: .seconds(1))
                open = true
            }
            .modifier(ProbeSheet(open: $open))
    }
}

private struct ProbeSheet: ViewModifier {
    @Binding var open: Bool
    func body(content: Content) -> some View {
        if UserDefaults.standard.bool(forKey: "card") {
            // Fills its page, as Housesitter's does, so the card has the page's room.
            OuroFoldReader { _, _ in content.frame(maxWidth: .infinity, maxHeight: .infinity).ouroFoldSheet(isPresented: $open, closeLabel: nil) { Chat() } }
        } else { content.sheet(isPresented: $open) { Chat() } }
    }
}

private struct Chat: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var count = UserDefaults.standard.integer(forKey: "cached")
    @State private var sent: Int?

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
                Group {
                    if bug { OldList { rows }.padding(.horizontal) } else { OuroMessageList("Conversation", sent: sent) { rows } }
                }
                .onAppear { if let found = UserDefaults.standard.string(forKey: "find").flatMap(Int.init) { Task { page.scrollTo(found, anchor: .top) } } }
            }
            .background { Color(red: 0.05, green: 0.2, blue: 0.12).ignoresSafeArea() }
            .safeAreaInset(edge: .bottom) {
                Group {
                    // 1.18's message box had no way to put the keyboard away.
                    if bug { TextField("Message", text: $draft, axis: .vertical).padding(12).background(.black, in: .rect(cornerRadius: 16)) } else { OuroComposer("Message", text: $draft) { _ in draft = ""; count += 1; sent = count } }
                }
                    .padding(.horizontal, 24).padding(.vertical, 8)
                    .background { Color(red: 0.05, green: 0.2, blue: 0.12).ignoresSafeArea() }
            }
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .environment(\.colorScheme, .dark)
        .task {
            try? await Task.sleep(for: .seconds(1))
            if count == 0 { count = 60 }
        }
    }

    @ViewBuilder private var rows: some View {
        if count == 0 { OuroMessage(role: .system) { Text("Getting your conversation…") } }
        ForEach(0..<count, id: \.self) { i in
            OuroMessage(role: i % 3 == 0 ? .user : .assistant, name: "Housesitter") {
                Text(verbatim: "Message \(i). " + String(repeating: "The kitchen Mac is awake and well. ", count: i == 59 ? 30 : i % 9 == 4 ? 60 : i * 7 % 12))
            }
        }
    }
}

/// `OuroMessageList` as it was in 1.18.0, for the checks to go on catching.
private struct OldList<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var atEnd = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) { content }.padding(.horizontal, 16).padding(.bottom, UserDefaults.standard.bool(forKey: "blank") ? 600 : 16)
                Color.clear.frame(height: 1).id("end")
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top + $0.containerSize.height >= $0.contentSize.height - 24 } action: { atEnd = $1 }
            .overlay(alignment: .bottom) {
                if !atEnd {
                    Button("Jump to latest", systemImage: "arrow.down") { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                        .padding(12).background(.green, in: Capsule()).padding(.bottom, 12)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation")
    }
}
