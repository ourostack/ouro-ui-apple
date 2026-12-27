import OuroHX
import SwiftUI
import UIKit
import UserNotifications

let args = ProcessInfo.processInfo.arguments
func arg(_ name: String, _ or: String = "") -> String {
    guard let i = args.firstIndex(of: "-" + name), i + 1 < args.count else { return or }
    return args[i + 1]
}

@main struct ThrowawayApp: App {
    var body: some Scene {
        WindowGroup {
            page.ouroTheme(.pearl).preferredColorScheme(arg("dark") == "1" ? .dark : .light)
        }
    }
    @ViewBuilder var page: some View {
        switch arg("page") {
        case "avatar": AvatarPage()
        case "buttons": ButtonsPage()
        case "sheets": SheetsPage()
        case "walk": WalkPage()
        case "pop": PopPage()
        case "bad": BadPage()
        #if HAS_SENT
        case "chat": ChatPage()
        #endif
        default: Text("Hello, plain page").padding()
        }
    }
}

// MARK: #438
struct AvatarPage: View {
    @State private var arrived = false
    static let picture: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90)).image { c in
        UIColor(red: 1, green: 0, blue: 0, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 90, height: 90))
    }
    static let url: URL = {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("red.png")
        try? picture.pngData()?.write(to: u); return u
    }()
    func row(_ id: String, @ViewBuilder _ v: () -> some View) -> some View {
        HStack { v(); Spacer() }.frame(height: 62)
            .overlay(alignment: .trailing) { Text(id).font(.caption2).accessibilityIdentifier("row." + id) }
    }
    var body: some View {
        VStack(spacing: 4) {
            row("symbol") { OuroAvatar(name: nil, systemImage: "person.fill") }
            row("symbol-square") { OuroAvatar(name: nil, systemImage: "person.fill", shape: .square) }
            row("symbol-agent") { OuroAvatar(name: nil, systemImage: "person.fill", shape: .agent) }
            row("initials") { OuroAvatar(name: nil, initials: "AL") }
            row("symbol-named") { OuroAvatar(name: "Ana Lind", systemImage: "person.fill") }
            row("picture") { OuroAvatar(name: nil, image: Image(uiImage: Self.picture)) }
            row("nothing") { OuroAvatar(name: nil) }
            row("late") { OuroAvatar(name: arrived ? "Ana Lind" : nil, systemImage: "person.fill") }
            Button("Name arrives") { arrived = true }
        }.padding()
    }
}

// MARK: #495
struct ButtonsPage: View {
    @State private var off = true
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Toggle("Disabled", isOn: $off).accessibilityIdentifier("off")
                HStack(spacing: 20) {
                    Button("Back step") {}.buttonStyle(.ouro(.plain)).disabled(off).accessibilityIdentifier("b.style")
                    Button("Close") {}.buttonStyle(.ouro(.plain)).accessibilityIdentifier("b.close")
                }
                OuroButton("Small", variant: .plain, size: .sm) {}.disabled(off).accessibilityIdentifier("b.sm")
                OuroButton("Large words", variant: .plain, size: .lg) {}.disabled(off).accessibilityIdentifier("b.lg")
                OuroButton("Pill shape", variant: .plain, shape: .pill) {}.disabled(off).accessibilityIdentifier("b.pill")
                OuroButton("With a symbol", systemImage: "trash", variant: .plain) {}.disabled(off).accessibilityIdentifier("b.symbol")
                OuroButton("Full width", variant: .plain, fullWidth: true) {}.disabled(off).accessibilityIdentifier("b.full")
                OuroButton("Outline, to compare", variant: .outline) {}.disabled(off).accessibilityIdentifier("b.outline")
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: #498
struct SheetsPage: View {
    @State private var open = ""
    @State private var words = ""
    @State private var detent: PresentationDetent = .medium
    func on(_ k: String) -> Binding<Bool> { Binding(get: { open == k }, set: { open = $0 ? k : "" }) }
    @ViewBuilder var inside: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Name", text: $words).textFieldStyle(.roundedBorder).accessibilityIdentifier("s.field")
            OuroButton("Save", fullWidth: true) { open = "" }.accessibilityIdentifier("s.save")
        }
    }
    @ViewBuilder var own: some View {
        VStack { Text("My own sheet").font(.headline); inside; Spacer() }.padding(24)
            .background(alignment: .bottom) { Color.orange.frame(height: 40).ignoresSafeArea() }
    }
    var body: some View {
        VStack(spacing: 12) {
            ForEach(["fold-medium", "fold-large", "ouro-fitted", "ouro-medium", "ouro-large", "system-medium"], id: \.self) { k in
                Button(k) { detent = .medium; open = k }.accessibilityIdentifier("open." + k)
            }
        }
        .ouroFoldSheet(isPresented: on("fold-medium")) { own.presentationDetents([.medium, .large], selection: $detent) }
        .background { Color.clear.ouroFoldSheet(isPresented: on("fold-large")) { own.presentationDetents([.large]).presentationDragIndicator(.visible) } }
        .background { Color.clear.ouroSheet(isPresented: on("ouro-fitted"), title: "Fitted") { inside } }
        .background { Color.clear.ouroSheet(isPresented: on("ouro-medium"), title: "Medium", detents: [.medium, .large]) { inside } }
        .background { Color.clear.ouroSheet(isPresented: on("ouro-large"), title: "Large", detents: [.large]) { inside } }
        .background { Color.clear.sheet(isPresented: on("system-medium")) { own.presentationDetents([.medium]) } }
    }
}

// MARK: #485, #510. The Chefs page always has the fault behind its row when -bug 1: no way back.
struct WalkPage: View {
    @State private var path: [String] = []
    var body: some View {
        TabView {
            NavigationStack(path: $path) {
                List {
                    Button("Open Chefs") {
                        guard let s = Double(arg("late", "0")), s >= 0 else { return }
                        Task { try? await Task.sleep(for: .seconds(s)); path.append("chefs") }
                    }.accessibilityIdentifier("open.chefs")
                    NavigationLink("Soup", value: "soup").accessibilityIdentifier("dish.soup")
                }
                .navigationTitle("Kitchen")
                .navigationDestination(for: String.self) { where_ in
                    switch where_ {
                    case "chefs":
                        List { NavigationLink("Ada", value: "ada").accessibilityIdentifier("dish.ada"); Text("Every chef we know") }.navigationTitle("Chefs")
                    case "ada":
                        Text("Ada cooks").navigationTitle("Ada").navigationBarBackButtonHidden(arg("bug") == "1")
                    default: Text("Soup is hot").navigationTitle("Soup")
                    }
                }
            }.tabItem { Label("Kitchen", systemImage: "house") }
            Text("Saved things").tabItem { Label("Saved", systemImage: "bookmark") }
        }
    }
}

// MARK: #499
struct PopPage: View {
    @State private var kind = ""
    func on(_ k: String) -> Binding<Bool> { Binding(get: { kind == k }, set: { if !$0 { kind = "" } }) }
    var body: some View {
        NavigationStack {
            List(0..<12) { Text("Row \($0)") }.navigationTitle("Home")
                .popover(isPresented: on("popover")) { Text("Look at this").padding().presentationCompactAdaptation(.popover) }
        }
        .sheet(isPresented: on("sheet")) { VStack { Text("What's new"); Button("Close") { kind = "" } }.presentationDragIndicator(.visible) }
        .fullScreenCover(isPresented: on("cover")) { VStack { Text("Welcome"); Button("Close") { kind = "" } } }
        .alert("Rate us", isPresented: on("alert")) { Button("OK") {} }
        .confirmationDialog("Choose", isPresented: on("dialog"), titleVisibility: .visible) { Button("One") {} }
        .overlay(alignment: .bottom) {
            if kind == "card" { VStack { Text("Try our new thing"); Button("Close") { kind = "" } }.padding(30).background(.regularMaterial, in: .rect(cornerRadius: 20)).padding() }
        }
        .task {
            try? await Task.sleep(for: .seconds(Double(arg("after", "1")) ?? 1))
            if arg("kind") == "permission" { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) } else { kind = arg("kind") }
        }
    }
}

// MARK: #542. A sheet of words and a tiny button, for Feel to refuse.
struct BadPage: View {
    var body: some View {
        VStack { Button("Tiny") {}.font(.system(size: 9)).accessibilityIdentifier("bad.tiny"); Spacer(); Text("Words at the edge of the screen").frame(maxWidth: .infinity, alignment: .leading) }
    }
}

// MARK: #456
#if HAS_SENT
struct ChatPage: View {
    struct Line: Identifiable { let id: Int; let mine: Bool; let words: String }
    @State private var lines = (0..<24).map { Line(id: $0, mine: $0 % 3 == 0, words: "Message \($0). Some words to give it a line or two on a phone.") }
    @State private var sent: Int?
    var body: some View {
        VStack(spacing: 0) {
            OuroMessageList("Chat", sent: sent.map(AnyHashable.init)) {
                ForEach(lines) { l in
                    OuroMessage(role: l.mine ? .user : .assistant, name: l.mine ? nil : "Sam") {
                        Text(l.words).accessibilityIdentifier("line.\(l.id)")
                    }
                }
            }.accessibilityIdentifier("list")
            Button("Send") { send() }.accessibilityIdentifier("send").padding(8)
        }
    }
    func send() {
        let id = lines.count
        lines.append(Line(id: id, mine: true, words: "My message \(id)"))
        sent = id
        Task {
            try? await Task.sleep(for: .milliseconds(Int(arg("reply", "300")) ?? 300))
            lines.append(Line(id: id + 1, mine: false, words: "The answer \(id + 1), which runs on for a few lines, so that it takes up a good deal of the screen and the end moves down by a lot when it lands."))
        }
    }
}
#endif
