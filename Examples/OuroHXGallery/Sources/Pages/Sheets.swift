@_spi(OuroReplay) import OuroHX
import SwiftUI

final class SheetsGalleryPage: GalleryComponentPage {
    override class var page: String { "sheet" }
    override class var title: String { "Sheets" }
    override class var aliases: [String] { ["sheets"] }
    @MainActor override class var content: AnyView {
        AnyView(Group { if UserDefaults.standard.bool(forKey: "sheetReplay") { SheetReplay() } else if SheetHandover.kind == "rows" { SheetRows() } else if SheetHandover.kind != nil { SheetHandover() } else { SheetsPage() } })
    }
}

/// `-handover ours` (`.ouroSheet`) or `own` (`.ouroFoldSheet`): one sheet, open from launch, whose page counts the
/// times it was told the sheet closed, for KeptPlaceTests. `-handoverClose 0.7` has the app close it that long after the
/// page first appears, and `-handoverCloseWithSwap 1` in the same update as the swap. `-handoverLate 0.5` has each layout after the first open it that long after it appears.
/// `-handoverPersonCloses 2.5` closes it from inside that long after the page first appears, as a swipe does, and with
/// `-handoverAppButton 1` as a button of the app's own does.
private struct SheetHandover: View {
    static var kind: String? { UserDefaults.standard.string(forKey: "handover") }
    private static func seconds(_ key: String) -> Double? {
        UserDefaults.standard.object(forKey: key) == nil ? nil : UserDefaults.standard.double(forKey: key)
    }
    @OuroKeptState private var closes = 0
    @OuroKeptState private var began: Date? = nil
    @OuroKeptState private var kept = true
    @State private var local = false

    private var open: Binding<Bool> { Self.seconds("handoverLate") == nil ? $kept : $local }

    var body: some View {
        Text("Closed \(closes) times").accessibilityIdentifier("handover.closes")
            .ouroSheet(isPresented: Self.kind == "ours" ? open : .constant(false), title: "Handover", onDismiss: { closes += 1 }) {
                Inside(began: began, open: open)
            }
            .ouroFoldSheet(isPresented: Self.kind == "own" ? open : .constant(false), onDismiss: { closes += 1 }) {
                VStack {
                    Inside(began: began, open: open)
                    Button("Close") { open.wrappedValue = false }
                }
            }
            // `-handoverCloseOnArrival 1`: the layout after the first closes it as it appears.
            .onAppear { if began != nil, UserDefaults.standard.bool(forKey: "handoverCloseOnArrival") { open.wrappedValue = false } }
            .onReceive(NotificationCenter.default.publisher(for: FoldPane.swaps)) { _ in
                if UserDefaults.standard.bool(forKey: "handoverCloseWithSwap") { open.wrappedValue = false }
            }
            .task {
                let first = began == nil, start = began ?? .now
                began = start
                if let late = Self.seconds("handoverLate") {
                    if !first { try? await Task.sleep(for: .seconds(late)) }
                    local = true
                }
                guard let close = Self.seconds("handoverClose") else { return }
                try? await Task.sleep(for: .seconds(max(0, close + start.timeIntervalSinceNow)))
                if !Task.isCancelled { open.wrappedValue = false }
            }
    }
}

/// What the handover's sheet holds. Only a copy that is up by then closes itself, so one that rises later is seen.
private struct Inside: View {
    let began: Date?
    @Binding var open: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Text("In the sheet").accessibilityIdentifier("handover.inside")
            .task(id: began) {
                guard let began, UserDefaults.standard.object(forKey: "handoverPersonCloses") != nil else { return }
                let left = UserDefaults.standard.double(forKey: "handoverPersonCloses") + began.timeIntervalSinceNow
                guard left > 0 else { return }
                try? await Task.sleep(for: .seconds(left))
                guard !Task.isCancelled else { return }
                if UserDefaults.standard.bool(forKey: "handoverAppButton") { open = false } else { dismiss() }
            }
    }
}

/// `-handover rows`: two rows, each with a sheet of the same type. Next closes the first's and opens the second's while
/// the first is still leaving; Both opens the second's with the first's still open. The
/// second row is added a second after the first, or `-rowLoads 5` seconds after. Each row counts the times it was told its
/// own closed.
private struct SheetRows: View {
    @State private var loaded = false

    var body: some View {
        VStack { Row(name: "First", opens: true); if loaded { Row(name: "Second", opens: false) } }
            .task { try? await Task.sleep(for: .seconds(max(1, UserDefaults.standard.double(forKey: "rowLoads")))); loaded = true }
    }

    private struct Row: View {
        static let next = Notification.Name("gallery.handover.next")
        let name: String
        @State var opens: Bool
        @State private var closes = 0

        var body: some View {
            Text("\(name) closed \(closes) times").accessibilityIdentifier("handover.\(name)")
                .ouroSheet(isPresented: $opens, title: name, onDismiss: { closes += 1 }) {
                    Button("Next") {
                        opens = false
                        Task {
                            try? await Task.sleep(for: .seconds(0.1))
                            NotificationCenter.default.post(name: Self.next, object: nil)
                        }
                    }
                    Button("Both") { NotificationCenter.default.post(name: Self.next, object: nil) }
                }
                .onReceive(NotificationCenter.default.publisher(for: Self.next)) { _ in if name == "Second" { opens = true } }
        }
    }
}

/// `-sheetReplay 1`: core's sheet case `scrolling-cookbooks`, open, for SheetReplayTests. What the app heard and what was
/// announced are on the page behind it, as the JSON the comparison reads.
private struct SheetReplay: View {
    private struct Heard: Encodable {
        struct Fired: Encodable { var event = "close"; var reason: String }
        var fires: [Fired] = []
        var announce: [String] = []
        var gone = 0
    }

    @State private var open = false
    /// The sheet's height, which SheetReplayTests sets so that its body shows 240 points on screen.
    private let height = UserDefaults.standard.object(forKey: "sheetReplayHeight") == nil ? 324 : CGFloat(UserDefaults.standard.double(forKey: "sheetReplayHeight"))
    @State private var heard = Heard()
    private let cookbooks = ["Apple", "Apricot", "Berry", "Bread", "Cake", "Citrus", "Dinner", "Lunch", "Pasta", "Salad", "Soup", "Supper"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OuroButton("Open cookbook") { open = true }
            Text(verbatim: (try? JSONEncoder().encode(heard)).map { String(decoding: $0, as: UTF8.self) } ?? "")
                .accessibilityIdentifier("sheet.heard")
        }
        .ouroSheet(isPresented: $open, title: "Choose a cookbook", detents: [.height(height)], onDismiss: { heard.gone += 1 }, onClose: { heard.fires.append(.init(reason: $0.rawValue)) }) {
            VStack(spacing: 0) {
                ForEach(cookbooks, id: \.self) { Row(name: $0) { open = false } }
            }
            .modifier(DismissesOnceScrolled())
            #if os(iOS)
            .background { if let when = DismissesOncePulled.When.asked { DismissesOncePulled(when: when) } }
            #endif
        }
        .onAppear {
            OuroAnnounce.heard = { heard.announce.append($0) }
            open = true
        }
    }

    /// `-sheetReplayDismiss 40`: the app calls `dismiss()` once the cookbooks have scrolled that far; 0 is a second after
    /// they appear, with nobody touching them.
    private struct DismissesOnceScrolled: ViewModifier {
        @Environment(\.dismiss) private var dismiss
        @State private var scrolled = false
        /// Nil for an app that never does, or does it for a pull.
        private let far = UserDefaults.standard.string(forKey: "sheetReplayDismiss").flatMap(Double.init)

        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: Bool.self) { [far] in ($0.bounds(of: .scrollView)?.minY ?? 0) > (far ?? .infinity) } action: { scrolled = $0 }
                .onChange(of: scrolled) { if scrolled, far != 0 { dismiss() } }
                .task {
                    guard far == 0 else { return }
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { dismiss() }
                }
        }
    }

    #if os(iOS)
    /// `-sheetReplayDismiss pull`: the app calls `dismiss()` while a finger pulls the sheet away. `-sheetReplayDismiss let-go`:
    /// while it springs back from a pull let go early. It reads where the sheet is drawn, since UIKit moves it, not SwiftUI.
    private struct DismissesOncePulled: UIViewRepresentable {
        enum When: String {
            case pull, letGo = "let-go"
            static var asked: When? { UserDefaults.standard.string(forKey: "sheetReplayDismiss").flatMap(When.init) }
        }

        let when: When
        @Environment(\.dismiss) private var dismiss

        func makeUIView(context: Context) -> Probe { Probe(when: when) { dismiss() } }
        func updateUIView(_ probe: Probe, context: Context) {}

        final class Probe: UIView {
            private let when: When
            private let dismiss: () -> Void
            private var link: CADisplayLink?
            /// How high the sheet rose, and how far down it has been pulled since.
            private var rest = CGFloat.infinity
            private var lowest = -CGFloat.infinity
            private var still = 0

            init(when: When, dismiss: @escaping () -> Void) {
                self.when = when
                self.dismiss = dismiss
                super.init(frame: .zero)
            }

            required init?(coder: NSCoder) { nil }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                link?.invalidate()
                link = window == nil ? nil : CADisplayLink(target: self, selector: #selector(look))
                link?.add(to: .main, forMode: .common)
            }

            @objc private func look() {
                guard let drawn = layer.presentation(), let screen = window?.layer.presentation() else { return }
                let top = drawn.convert(CGPoint.zero, to: screen).y
                // Not before it has risen and stood still for half a second.
                guard still >= 30 else {
                    still = abs(top - rest) < 0.5 ? still + 1 : 0
                    rest = top
                    return
                }
                lowest = max(lowest, top)
                guard lowest > rest + 25, when == .pull || (top < lowest - 5 && top > rest + 1) else { return }
                link?.invalidate()
                dismiss()
            }
        }
    }
    #endif

    private struct Row: View {
        let name: String
        let pick: () -> Void
        /// 46 points in a sheet, which iOS draws at 96%: 44 on screen.
        @Environment(\.ouroTouchTarget) private var target
        var body: some View {
            Button(action: pick) { Text(name).frame(maxWidth: .infinity, minHeight: target, alignment: .leading).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
    }
}

struct SheetsPage: View {
    // `-openLate 1` opens it just after the page appears, for KeptPlaceTests.
    @State private var open = opensAtLaunch
    private static var opensLate: Bool { UserDefaults.standard.bool(forKey: "openLate") }
    @State private var filters = false
    @State private var grown = false
    private var saveDetents: Set<PresentationDetent>? {
        switch UserDefaults.standard.string(forKey: "sheetDetent") {
        case "large": [.large]
        case "medium": [.medium]
        case "both": [.medium, .large]
        case "custom": [.height(300), .fraction(0.95)]
        case "grows": grown ? [.medium, .large] : [.medium]
        default: nil
        }
    }
    // `-sheetKeyboard 1` opens the naming sheet at launch, its field focused, so the keyboard is up.
    @State private var naming = UserDefaults.standard.bool(forKey: "sheetKeyboard")
    @State private var name = ""
    @State private var notes = ""
    private static var withNotes: Bool { UserDefaults.standard.bool(forKey: "sheetNotes") }
    @State private var picked = "Weeknights"
    // `-foldSheet 1` opens a sheet of the app's own design at launch (`.ouroFoldSheet`), for FoldPostureTests on an
    // iPhone Duo. Nothing on the page opens it, so the page reads the same without the flag. Kept: with `-foldLayouts 1`
    // the gallery builds this page again as the Duo opens and shuts, and the sheet stays open. `-foldSheet chat` opens
    // a chat in it.
    @OuroKeptState private var own = UserDefaults.standard.string(forKey: "foldSheet") != nil
    @Environment(\.ouroToast) private var toast

    private func grow() async {
        guard UserDefaults.standard.string(forKey: "sheetDetent") == "grows" else { return }
        try? await Task.sleep(for: .seconds(2))
        grown = true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OuroButton("Save to cookbook", systemImage: "book") { open = true }
                .accessibilityIdentifier("sheet.open")
            OuroButton("Filters", variant: .soft) { filters = true }
            OuroButton("New cookbook", variant: .soft) { naming = true }
            RecipeFeed()
        }
        // `-sheetDetent large` shows it at full height, where iOS draws it unscaled, for the audit's clipped-text check;
        // `-sheetDetent medium` at half height, shorter than its content at the largest sizes; `both` and `custom` can be
        // pulled up, and `grows` only from two seconds after it opens. `-sheetRecord 1` keeps every place its rows are drawn in, for FoldPostureTests.
        .ouroSheet(isPresented: $open, title: "Save to cookbook", description: "Pick where this recipe lives.",
                   detents: saveDetents) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(["Weeknights", "Sunday bakes", "Party food"], id: \.self) { name in
                    CookbookRow(name: name, picked: $picked)
                    // Settings' hairline between rows, not after the last.
                    if name != "Party food" { Divider() }
                }
                // With `-settings 1`, the setting the sheet is drawn in, for the same-tree test: the sheet hides the
                // page's header, and its marker, from accessibility.
                GallerySettingMarker()
            }
            #if os(iOS)
            .background { if UserDefaults.standard.bool(forKey: "sheetRecord") { DrawnPlaces() } }
            #endif
            .task { await grow() }
        } footer: {
            OuroButton("Save", fullWidth: true) {
                open = false
                toast("Saved to \(picked)", tone: .success)
            }
        }
        .task { if Self.opensLate { open = true } }
        .task { await play("sheet", hold: 3, forth: { open = true }, back: { open = false }) }
        .ouroFoldSheet(isPresented: $own) {
            if UserDefaults.standard.string(forKey: "foldSheet") == "chat" { OwnChat() } else { OwnSheet().presentationDetents(saveDetents ?? [.medium]).task { await grow() } }
        }
        // A sheet with a field that takes focus, the keyboard up: with it, at the largest sizes, the words above scroll
        // and the action keeps its height.
        // `-sheetDetent large` gives it a detent, so the keyboard covers its bottom rather than iOS lifting it.
        .ouroSheet(isPresented: $naming, title: "New cookbook", description: "Name it after what goes inside.",
                   detents: UserDefaults.standard.string(forKey: "sheetDetent") == "large" ? [.large] : nil, onDismiss: { name = "" }) {
            VStack(alignment: .leading, spacing: 12) {
                NameField(text: $name)
                // `-sheetNotes 1` adds a second field under the focused one: the sheet scrolls only as far toward its
                // actions as keeps the focused field in sight.
                if Self.withNotes { NotesField(text: $notes) }
                GallerySettingMarker()
            }
        } footer: {
            OuroButton("Create cookbook", fullWidth: true) { naming = false }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .ouroSheet(isPresented: $filters, title: "Filters", detents: [.medium, .large]) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Quick, vegetarian, one pot.")
                // A toast sent with the sheet open shows above it.
                OuroButton("Remember these", variant: .soft) {
                    // `-toastSeconds 0` keeps it until dismissed, for a UI test on a runner slower than five seconds.
                    let seconds = UserDefaults.standard.object(forKey: "toastSeconds").map { _ in UserDefaults.standard.double(forKey: "toastSeconds") }
                    toast("Filters remembered", tone: .success, duration: seconds.map { OuroToastDuration.seconds($0) } ?? .automatic)
                }
            }
        }
    }
}

#if os(iOS)
/// Keeps each place it is drawn in while on screen, frame by frame: its left edge in the window, and its width before the
/// sheet's own scaling. Its accessibility value is "66 334|60 334", oldest first.
private struct DrawnPlaces: UIViewRepresentable {
    func makeUIView(context: Context) -> Recorder { Recorder() }
    func updateUIView(_ view: Recorder, context: Context) {}
    static func dismantleUIView(_ view: Recorder, coordinator: ()) { view.link?.invalidate() }

    final class Recorder: UIView {
        fileprivate var link: CADisplayLink?
        private var places: [String] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isAccessibilityElement = true
            accessibilityIdentifier = "sheet.places"
            isUserInteractionEnabled = false
            link?.invalidate()
            link = window == nil ? nil : CADisplayLink(target: self, selector: #selector(look))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func look() {
            guard let window else { return }
            let shown = layer.presentation() ?? layer, frame = shown.convert(shown.bounds, to: window.layer.presentation() ?? window.layer)
            guard shown.bounds.width > 0, frame.minY < window.bounds.height else { return }
            let place = "\(Int(frame.minX.rounded())) \(Int(shown.bounds.width.rounded()))"
            if places.last != place { places.append(place); accessibilityValue = places.joined(separator: "|") }
        }
    }
}
#endif

/// A sheet's text field, focused as it appears, as a naming sheet's usually is.
private struct NameField: View {
    @Binding var text: String
    @Environment(\.ouroTouchTarget) private var target
    @Environment(\.ouroColors) private var colors
    @FocusState private var focused: Bool

    var body: some View {
        // Vertical, so at the largest sizes the words wrap rather than run out of the field.
        TextField("Name", text: $text, prompt: Text("Suppers"), axis: .vertical)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: target)
            .background(colors.card, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.border))
            .accessibilityIdentifier("sheet.name")
            .focused($focused)
            // `-sheetFocus 0` leaves the keyboard down, so the sheet is seen at its own height.
            .onAppear { focused = UserDefaults.standard.object(forKey: "sheetFocus") == nil }
    }
}

/// A second, taller field under the name.
private struct NotesField: View {
    @Binding var text: String
    @Environment(\.ouroTouchTarget) private var target
    @Environment(\.ouroColors) private var colors

    var body: some View {
        TextField("Notes", text: $text, prompt: Text("What goes in it, and who it\u{2019}s for"), axis: .vertical)
            .lineLimit(4, reservesSpace: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: target)
            .background(colors.card, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(colors.border))
            .accessibilityIdentifier("sheet.notes")
    }
}

/// A row sized by `ouroTouchTarget`, so it is 44 points as drawn inside the sheet.
private struct CookbookRow: View {
    let name: String
    @Binding var picked: String
    @Environment(\.ouroTouchTarget) private var target
    @Environment(\.ouroColors) private var colors

    var body: some View {
        Button {
            picked = name
        } label: {
            // Settings' pattern: the name, and a checkmark at the trailing edge on the one chosen.
            HStack {
                Text(name)
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(colors.primary)
                    .opacity(picked == name ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked == name ? .isSelected : [])
    }
}

/// A chat in `.ouroFoldSheet`, its message box over the list's bottom edge in a navigation stack, as Housesitter's is:
/// only so did the keyboard hide the last message (a stacked message box, as on the Chat page, never did). It answers two
/// seconds after a send. Until the message is taken, sooner or later each time, the box says why Send is off, so it grows
/// and shrinks as the list goes to its end.
private struct OwnChat: View {
    @State private var draft = ""
    @State private var said: [String] = []
    @State private var sending: String?
    /// The message box's line comes a pass after the message, as in Housesitter: the end moves once the list has set out.
    @State private var waiting = false
    @State private var working = false

    private func send(_ words: String) {
        draft = ""
        sending = words
        Task {
            try? await Task.sleep(for: .seconds(0.1 + 0.03 * Double(said.count / 2 % 10)))
            said.append(words)
            sending = nil
            working = true
            try? await Task.sleep(for: .seconds(max(2, UserDefaults.standard.double(forKey: "answerAfter"))))
            said.append("Here is **all** of it.\n\n- The oven is warm.\n- The tin is lined.\n\n" + String(repeating: "The dough is resting and the oven is warm. ", count: 14) + "\n\nThat is the end of answer \(said.count / 2 + 1).")
            working = false
        }
    }

    var body: some View {
        NavigationStack {
            OuroMessageList("Conversation", sent: sending) {
                ForEach(1...40, id: \.self) { i in
                    OuroMessage(role: i % 3 == 0 ? .user : .assistant, name: "Ouro") {
                        Text(verbatim: "Message \(i). " + String(repeating: "The dough is resting. ", count: i * 7 % 12))
                            .accessibilityIdentifier(i == 40 ? "fold.chat.last" : "")
                    }
                }
                ForEach(Array(said.enumerated()), id: \.offset) { row in
                    if row.offset % 2 == 0 {
                        OuroMessage(role: .user) { Text(verbatim: row.element) } footer: { Text(working ? "Not read yet" : "Read").font(.footnote) }
                    } else {
                        OuroMessage(role: .assistant, name: "Ouro") { OuroMarkdown(row.element) }
                    }
                }
                if let sending { OuroMessage(role: .user) { Text(verbatim: sending) }.pending(true) }
                if working { OuroMessage(role: .assistant, name: "Ouro", streaming: true) { Text("Has your message and is working on it") } }
            }
            .safeAreaInset(edge: .bottom) {
                OuroComposer("Message Ouro", text: $draft, sendDisabledReason: waiting ? "Sending your last message" : nil) { send($0) }.padding(12)
            }
            .onChange(of: sending) { waiting = sending != nil }
            .navigationTitle("Chat")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
}

/// A sheet of the app's own design, for `.ouroFoldSheet`: its Done closes it through the environment, which works as
/// a system sheet and on a book's page.
private struct OwnSheet: View {
    @Environment(\.ouroFoldSheetClose) private var close
    @OuroKeptState private var name = ""

    var body: some View {
        VStack(spacing: 12) {
            // Scrolls, with nothing around it for VoiceOver: the sheet must still read it before Close.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A sheet of your own")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("fold.sheet.own")
                    Text("Its header and actions are the app's. In a book it rests on one page.")
                    OuroTextField("Menu name", text: $name, placeholder: "Suppers")
                        .accessibilityIdentifier("fold.sheet.own.name")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #if os(iOS)
                .background { if UserDefaults.standard.bool(forKey: "sheetRecord") { DrawnPlaces() } }
                #endif
            }
            .accessibilityIdentifier("fold.sheet.own.card")
            OuroButton("Done", fullWidth: true) { close() }
        }
        .padding(20)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { Self.placeCaret(in: $0.object) }
        #endif
    }

    #if os(iOS)
    /// `-caretIn "Suppers for| six"`: once that has been typed, the caret goes to the bar. For FoldPostureTests: neither a
    /// tap nor an arrow key from XCUITest moves it on a Duo.
    private static func placeCaret(in field: Any?) {
        guard let parts = UserDefaults.standard.string(forKey: "caretIn")?.components(separatedBy: "|"), parts.count == 2,
              let field = field as? UITextField, field.text == parts.joined() else { return }
        Task { @MainActor in
            guard let caret = field.position(from: field.beginningOfDocument, offset: parts[0].utf16.count) else { return }
            field.selectedTextRange = field.textRange(from: caret, to: caret)
        }
    }
    #endif
}
