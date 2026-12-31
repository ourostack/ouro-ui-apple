import OuroFeelRecorder
import OuroHX
import SwiftUI

func argument(_ name: String) -> String { UserDefaults.standard.string(forKey: name) ?? "" }

@main struct ProbeApp: App {
    init() { OuroFeelRecorder.installIfRequested() }
    var body: some Scene {
        WindowGroup {
            switch argument("page") {
            case "fold": FoldPage()
            case "typing": TypingPage()
            default: SendPage(kind: argument("page"))
            }
        }
    }
}

/// A main job with a Send button. `kind` is what goes wrong as it's pressed.
struct SendPage: View {
    let kind: String
    @State private var away: CGFloat = 0
    @State private var sheet = false
    @State private var sent = 0

    var body: some View {
        VStack(spacing: 24) {
            Text("Wheel of dinners").font(.title2)
            Text("Leftover soup").padding().frame(maxWidth: .infinity).background(.yellow.opacity(0.3)).offset(y: kind == "still" ? 0 : away)
            Text("Rice and beans").padding().frame(maxWidth: .infinity).background(.green.opacity(0.3)).offset(y: kind == "two" ? away : 0)
            Spacer()
            Text("Sent \(sent)")
            Button("Send") { send() }.buttonStyle(.borderedProminent).accessibilityIdentifier("send")
        }
        .padding(24)
        .sheet(isPresented: $sheet) { Text("Sent to the kitchen").presentationDetents([.medium]) }
    }

    private func send() {
        sent += 1
        if kind == "behind" { sheet = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(kind == "behind" ? 900 : 400))
            if kind == "glide" {
                withAnimation(.easeInOut(duration: 0.4)) { away = 48 }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeInOut(duration: 0.4)) { away = 0 }
            } else {
                away = 48
                try? await Task.sleep(for: .milliseconds(150))
                away = 0
            }
        }
    }
}

/// A different layout for each posture, each with its own box, as Poopalz had.
struct FoldPage: View {
    @State private var words = ""
    @State private var log: [String] = []
    private var rules: OuroFoldPosture.Rules {
        var rules = OuroFoldPosture.Rules()
        rules.flatFoldSplits = true
        return rules
    }
    var body: some View {
        OuroFoldReader(rules: rules) { posture, _ in
            let name = called(posture)
            Group {
                switch posture {
                case .tabletop: VStack { box(name); Spacer() }
                case .book: HStack { box(name); Spacer().frame(maxWidth: .infinity) }
                default: VStack { Text("One page"); box(name); Spacer() }
                }
            }
            .padding(24)
            .onChange(of: name, initial: true) { log.append(name) }
        }
    }
    private func called(_ posture: OuroFoldPosture) -> String {
        switch posture {
        case .single: "single"
        case .closed: "closed"
        case .tabletop: "tabletop"
        case .book: "book"
        }
    }
    private func box(_ name: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).accessibilityIdentifier("posture")
            Text("Given \(log.count)").accessibilityIdentifier("given").accessibilityValue(log.suffix(30).joined(separator: " "))
            TextField("Your own words", text: $words).textFieldStyle(.roundedBorder).accessibilityIdentifier("box")
        }
    }
}

/// A search field, and what goes wrong with it when the screen changes shape while it has the caret.
struct TypingPage: View {
    @State private var words = ""
    @State private var width: CGFloat = 0
    @FocusState private var typing: Bool
    private let bug = argument("bug")
    var body: some View {
        VStack {
            TextField("Search", text: bug == "deaf" ? .constant("") : $words).textFieldStyle(.roundedBorder).focused($typing).accessibilityIdentifier("search")
                .id(bug == "caret" ? width : 0)
            Spacer()
        }
        .padding(24)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
            defer { width = new }
            guard width != 0, new != width, typing else { return }
            if bug == "quits" { fatalError("the screen changed shape under the caret") }
            if bug == "words" { words = "" }
        }
    }
}
