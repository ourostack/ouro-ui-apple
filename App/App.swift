import OuroHX
import OuroIdeas
import SwiftUI

@main struct ProbeApp: App {
    private let page = UserDefaults.standard.string(forKey: "page") ?? "rows"
    var body: some Scene {
        WindowGroup {
            switch page {
            case "halves": Halves(whole: false)
            case "whole": Halves(whole: true)
            case "ideas": IdeasPages()
            default: Rows()
            }
        }
    }
}

/// Rows of every shape an app would write, with v1.26.0's initialisers.
struct Rows: View {
    @State private var presses: [String: Int] = [:]
    @State private var frames: [String: CGRect] = [:]
    private func press(_ name: String) { presses[name, default: 0] += 1 }
    private func measured(_ name: String, _ row: some View) -> some View {
        row.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[name] = $0 }
    }
    var body: some View {
        VStack(spacing: 12) {
            Text(presses.keys.sorted().map { "\($0)=\(presses[$0]!)" }.joined(separator: " ")).accessibilityIdentifier("presses")
            Text(frames.keys.sorted().map { k in let f = frames[k]!; return "\(k):\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))" }.joined(separator: " "))
                .font(.caption2).accessibilityIdentifier("frames")
            OuroItemGroup("Recipes") {
                measured("icon", OuroItem("Braised short ribs", description: "3 hours, serves six", systemImage: "flame", onPress: { press("icon") }))
                measured("plain", OuroItem("Lemon orzo", onPress: { press("plain") }))
                measured("picture", OuroItem("Apple cake", description: "An hour", onPress: { press("picture") }, media: { Color.orange }, actions: {
                    OuroButton("Save", variant: .outline, size: .sm) { press("save") }
                }))
                measured("still", OuroItem("Only to read", description: "Opens nothing"))
            }
            OuroItemGroup("Boxed", variant: .outline) {
                measured("boxed", OuroItem("A boxed row", description: "In an outline group", onPress: { press("boxed") }))
            }
            Spacer()
        }
        .padding()
    }
}

/// Two edge-to-edge pages side by side, or one, each with its own controls and told of no safe area, as below a view that ignores it.
struct Halves: View {
    let whole: Bool
    @State private var presses: [String: Int] = [:]
    @State private var told = ""
    private let safe: EdgeInsets? = UserDefaults.standard.bool(forKey: "readsSafeArea") ? nil : EdgeInsets()
    private func half(_ name: String, _ color: Color) -> some View {
        color.ouroImmersiveControls(isPresented: true, safeArea: safe) {
            HStack {
                Button("Close \(name)") { presses[name, default: 0] += 1 }.frame(minWidth: 44, minHeight: 44).background(.white, in: .capsule)
                Spacer()
            }
        } bottom: { Text("Foot \(name)") }
    }
    var body: some View {
        HStack(spacing: 0) {
            half("left", .teal)
            if !whole { half("right", .brown) }
        }
        .ignoresSafeArea()
        .overlay {
            VStack {
                Text("presses " + presses.keys.sorted().map { "\($0)=\(presses[$0]!)" }.joined(separator: " ")).accessibilityIdentifier("presses")
                Text(told).accessibilityIdentifier("bar")
            }.background(.white)
        }
        .task {
            while !Task.isCancelled {
                let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
                told = "bar \(scene?.statusBarManager?.statusBarFrame ?? .null) window \(scene?.windows.first?.bounds.size ?? .zero) safe \(scene?.windows.first?.safeAreaInsets.top ?? -1)"
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }
}

actor Log { static let shared = Log(); private(set) var lines: [String] = []; func add(_ s: String) { lines.append(s) } }

struct IdeasPages: View {
    @State private var ideas: Ideas
    @State private var log = ""
    @State private var openBoard = false
    init() {
        let side = UserDefaults.standard.string(forKey: "side") ?? "answered"
        let drawing = IdeasDrawing(screen: "screen", alone: "alone", says: "A timer drawn beside each step")
        var page = IdeasPage(others: [
            IdeasOther(id: "o1", words: "Sort recipes by what is in my fridge", place: .idea, drawing: drawing, count: 4),
            IdeasOther(id: "o2", words: "A bigger font while I cook", place: .building, line: "Being built now", count: 9),
        ], readBy: ["Anthropic"])
        switch side {
        case "answered": page.yours = [IdeasMine(id: "m1", words: "Let me mark the recipes I love", state: .no, answer: "No. The heart already keeps the ones you like.")]
        case "asked": page.yours = [IdeasMine(id: "m2", words: "A timer on each step", state: .asked, line: "A timer beside each step", drawing: drawing)]
        case "wanted": page.others[0] = IdeasOther(id: "o1", words: "Sort recipes by what is in my fridge", place: .idea, wanted: true, count: 5)
        case "new": page.new = IdeasNew(id: "n1", spot: "timer", name: "the timer")
        default: break
        }
        let sent = page
        _ideas = State(initialValue: Ideas(
            words: IdeasWords(app: "Suppers", questions: ["is there a step you always miss?"], readBy: ["Anthropic"]),
            store: IdeasStore(
                load: { await Log.shared.add("load"); return sent },
                send: { await Log.shared.add("send"); return IdeasMine(id: $0.id, words: $0.words) },
                yes: { IdeasMine(id: $0, words: "A timer on each step", state: .yes) },
                changeWords: { IdeasMine(id: $0, words: $1) },
                takeDown: { _ in }, takeAllBack: { await Log.shared.add("takeAllBack") },
                want: { IdeasOther(id: $0, words: "Sort recipes by what is in my fridge", wanted: $1, count: 5) },
                report: { _ in }, saw: { for s in $0 { await Log.shared.add("saw \(s.id) \(s.state)") } },
                picture: { _ in await Self.paper() })))
    }
    static func paper() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).pngData { c in
            UIColor.darkGray.setStroke(); let p = UIBezierPath(ovalIn: CGRect(x: 180, y: 80, width: 240, height: 240)); p.lineWidth = 8; p.stroke()
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                IdeasRow(ideas) { openBoard = true }
                IdeasSpot("timer", ideas) { Text("The timer itself") }
                Text(log).accessibilityIdentifier("log")
            }
            .navigationDestination(isPresented: $openBoard) { IdeasBoard(ideas) }
            .task { while !Task.isCancelled { log = "log " + (await Log.shared.lines.joined(separator: ", ")); try? await Task.sleep(for: .milliseconds(300)) } }
        }
    }
}
