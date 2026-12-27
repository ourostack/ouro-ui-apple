import OuroHX
import SwiftUI
import UIKit

let args = ProcessInfo.processInfo.arguments
func arg(_ name: String, _ or: String = "") -> String {
    guard let i = args.firstIndex(of: "-" + name), i + 1 < args.count else { return or }
    return args[i + 1]
}

@main struct ThrowawayApp: App {
    var body: some Scene {
        WindowGroup { page.ouroTheme(.pearl).preferredColorScheme(arg("dark") == "1" ? .dark : .light) }
    }
    @ViewBuilder var page: some View {
        switch arg("page") {
        case "sheets": SheetsPage()
        case "corner": CornerPage()
        case "pinned": PinnedPage()
        case "links": LinksPage()
        case "grab": GrabPage()
        default: ButtonsPage()
        }
    }
}

// MARK: #549. Plenty of buttons, and one that holds the main thread.
struct ButtonsPage: View {
    @State private var n = 0
    var body: some View {
        VStack(spacing: 16) {
            Text("Taps: \(n)")
            Button("Hold the main thread") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Thread.sleep(forTimeInterval: Double(arg("hold", "35"))!) }
            }.frame(minHeight: 48).accessibilityIdentifier("hold")
            ForEach(["Soup", "Bread", "Salad"], id: \.self) { w in
                Button(w) { n += 1 }.frame(maxWidth: .infinity, minHeight: 48).background(.gray.opacity(0.15)).accessibilityIdentifier("b." + w)
            }
        }.padding(24)
    }
}

// MARK: #556. The words in the sheet write down their own place and size every time either changes.
@MainActor @Observable final class Rec {
    static let shared = Rec()
    var text = "nothing yet"
    @ObservationIgnored var lines: [String] = []
    @ObservationIgnored var began = Date()
    func start() { lines = []; began = Date(); text = "sheet up" }
    func add(_ s: String) { lines.append("\(Int(Date().timeIntervalSince(began) * 1000))ms \(s)") }
    func gone() { add("GONE"); text = lines.joined(separator: " | ") }
}
struct Watched: View {
    @State private var words = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Send your friend a little something to brighten up a long and rather grey afternoon at work, with a note to go with it")
                .font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
                    Rec.shared.add("x\(Int(f.minX.rounded())) w\(Int(f.width.rounded())) h\(Int(f.height.rounded()))")
                }
                .accessibilityIdentifier("s.title")
            TextField("Name", text: $words).textFieldStyle(.roundedBorder).accessibilityIdentifier("s.field")
            Text("The line underneath")
            Button("Shut") { dismiss() }.frame(minHeight: 44).accessibilityIdentifier("s.shut")
            Spacer(minLength: 0)
        }
        .onAppear { Rec.shared.start() }
    }
}
struct SheetsPage: View {
    @State private var open = ""
    @State private var detent: PresentationDetent = .medium
    @State private var rec = Rec.shared
    func on(_ k: String) -> Binding<Bool> { Binding(get: { open == k }, set: { open = $0 ? k : "" }) }
    func gone() { Rec.shared.gone() }
    var body: some View {
        VStack(spacing: 12) {
            ForEach(["ouro-large", "ouro-both", "fold-large", "system-large"], id: \.self) { k in
                Button(k) { detent = .medium; open = k }.frame(minHeight: 44).accessibilityIdentifier("open." + k)
            }
            Text(rec.text).font(.system(size: 5)).lineLimit(2).accessibilityIdentifier("rec")
        }
        .ouroSheet(isPresented: on("ouro-large"), title: "Large", detents: [.large], onDismiss: gone) { Watched() }
        .background { Color.clear.ouroSheet(isPresented: on("ouro-both"), title: "Both", detents: [.medium, .large], onDismiss: gone) { Watched() } }
        .background { Color.clear.ouroFoldSheet(isPresented: on("fold-large"), onDismiss: gone) { Watched().padding(24).presentationDetents([.large]).presentationDragIndicator(.visible) } }
        .background { Color.clear.sheet(isPresented: on("system-large"), onDismiss: gone) { Watched().padding(24).presentationDetents([.large]).presentationDragIndicator(.visible) } }
    }
}

// MARK: #467. One small label in one corner, or a scrolling page, or a sheet in the lower half.
struct CornerPage: View {
    @State private var sheet = false
    var body: some View {
        let where_: Alignment = ["tl": .topLeading, "tr": .topTrailing, "bl": .bottomLeading, "br": .bottomTrailing][arg("at")] ?? .center
        ZStack(alignment: where_) {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if arg("at") == "scroll" {
                ScrollView { VStack(alignment: .leading, spacing: 10) { ForEach(0..<80) { Text("Line \($0) of a page that scrolls, with words all the way across it, right to the far side and under the clock as well").accessibilityIdentifier("line\($0)").frame(maxWidth: .infinity, alignment: .leading) } } }
            } else {
                Text("Label here").font(.footnote).accessibilityIdentifier("corner").padding(.vertical, 44).padding(.horizontal, 60)
            }
            if arg("at") == "sheet" { Color.clear.onAppear { sheet = true } }
        }
        .ignoresSafeArea(edges: arg("at") == "scroll" ? [] : .all)
        .sheet(isPresented: $sheet) {
            VStack(alignment: .leading, spacing: 16) {
                HStack { Button("iPhone") {}.frame(minHeight: 44); Spacer(); Button("iPad") {}.frame(minHeight: 44) }
                Text("Help for the thing you are looking at, in a line or two of words.").accessibilityIdentifier("help.content")
                Spacer()
            }.padding(24).presentationDetents([.medium])
        }
    }
}

// MARK: #507, after Spoonjoy's "Saved copy" row: words and a small close button over a page that scrolls.
struct PinnedPage: View {
    let style = arg("style", "cut"), bottom = arg("edge") == "bottom"
    var row: some View {
        HStack(spacing: 8) {
            if style != "lone" { Label("Saved copy", systemImage: "clock").font(.caption) }
            Button {} label: { Image(systemName: "xmark.circle").font(.caption.weight(.semibold)) }.buttonStyle(.plain).accessibilityLabel("Hide offline status")
        }
        .padding(.vertical, 4).padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity)
        .background { if style == "cut" { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    }
    var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<60) { i in
                    Text(i % 2 == 0 ? "Tomato soup with basil and a lot of toast" : "On the counter, 7 min · Serves 2 · by ari").font(i % 2 == 0 ? .headline : .subheadline)
                }
            }.padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityIdentifier("page")
    }
    var body: some View {
        if bottom { list.safeAreaInset(edge: .bottom, spacing: 0) { row } } else { list.safeAreaInset(edge: .top, spacing: 0) { row } }
    }
}

// MARK: #552, after Poopalz's sources sheet.
struct LinksPage: View {
    @State private var up = false
    var body: some View {
        Button("Open") { up = true }.frame(minWidth: 88, minHeight: 48).accessibilityIdentifier("open")
            .sheet(isPresented: $up) { inside.presentationDetents([.medium, .large]) }
    }
    func link(_ words: String, _ width: CGFloat? = nil) -> some View {
        Link(destination: URL(string: "https://example.com/" + String(words.count))!) {
            Label(words, systemImage: "book.closed").font(.caption.weight(.semibold)).multilineTextAlignment(.leading).frame(width: width, alignment: .leading).frame(minHeight: 44)
        }.accessibilityLabel("Source: " + words)
    }
    var inside: some View {
        GeometryReader { g in
            let full = g.size.width - 40, short = CGFloat(Double(arg("short", "17"))!)
            VStack(alignment: .leading, spacing: 14) {
                switch arg("kind", "many") {
                case "many":  // the reported sheet: no two end together
                    link("The longest one of them", full - short); link("A shorter one", full - short - 60); link("Another", full - short - 25); link("Small", 150)
                case "words":  // nothing sized by hand
                    link("Harvard Health: what a normal week looks like for most people"); link("The Mayo Clinic on fibre and water"); link("NHS, when to see someone"); link("Cleveland Clinic, the Bristol chart")
                case "together":  // two end at the same place: a real uneven sheet
                    link("One", full - short); link("Two", full - short); link("Three", 150)
                case "one": link("Only one", full - short)
                default:  // lopsided: 28 and 104, whole-width buttons
                    Button("Save") {}.frame(maxWidth: .infinity, minHeight: 48).background(.gray.opacity(0.2))
                    Button("Share") {}.frame(maxWidth: .infinity, minHeight: 48).background(.gray.opacity(0.2))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 32)
            .padding(.leading, arg("kind") == "lopsided" ? 28 : 20).padding(.trailing, arg("kind") == "lopsided" ? 104 : 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: #554. A sheet at full height with the handle iOS draws.
struct GrabPage: View {
    @State private var up = false
    var body: some View {
        Button("Open") { up = true }.frame(minWidth: 88, minHeight: 48).accessibilityIdentifier("open")
            .sheet(isPresented: $up) {
                ZStack(alignment: .top) {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                    VStack(spacing: 20) { Text("Where our facts come from").font(.title3.bold()); Button("A wide enough button") {}.frame(maxWidth: .infinity, minHeight: 48) }.padding(.horizontal, 20).padding(.top, 70)
                    if arg("own") == "1" { Button("Close") { up = false }.font(.caption2).frame(width: 76, height: 14).offset(y: -4).accessibilityIdentifier("own.close") }
                }
                .presentationDetents(arg("only") == "large" ? [.large] : [.medium, .large]).presentationDragIndicator(.visible)
            }
    }
}
