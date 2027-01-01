import OuroHX
public import SwiftUI

/// The page behind ``IdeasRow``: paper to write on, the person's own ideas and everybody else's. It is a scrolling page
/// with a title, so push it or put it in a sheet; closing it is the app's.
public struct IdeasBoard: View {
    private let ideas: Ideas

    public init(_ ideas: Ideas) { self.ideas = ideas }

    public var body: some View { IdeasBoardBody(ideas: ideas) }
}

private struct IdeasBoardBody: View {
    /// The news the board started at, until the person moves the page or writes.
    @State private var startedAt: String?
    /// Which board this is, because each window can have one.
    @State private var board = UUID()
    /// How far down the page is, and how far it was once it had started at the news. Nil until it has settled there.
    @State private var offset: CGFloat = 0
    @State private var startedOffset: CGFloat?
    let ideas: Ideas
    @Environment(\.ouroColors) private var colors

    private var asked: IdeasMine? {
        guard case .question(let id) = ideas.screen else { return nil }
        return ideas.yours.first { $0.id == id }
    }

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let asked {
                        IdeasQuestionPage(ideas: ideas, mine: asked)
                    } else if ideas.isRewording {
                        IdeasWriter(ideas: ideas)
                        OuroButton("Leave it as it was", variant: .plain) { ideas.backToBoard() }.disabled(ideas.isSending)
                    } else {
                        IdeasBoardList(ideas: ideas)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                // Only as far as it takes to show it, so an answer that's already in view moves nothing.
                .onChange(of: ideas.start, initial: true) { _, begins in
                    startedAt = begins.id
                    start(page)
                }
                // Only a drawing whose words need more room than it had moves anything, and never once the person has.
                // A tap on the status bar, VoiceOver and the keyboard move the page without touching it.
                .onChange(of: ideas.picturesDone) {
                    if let startedOffset, abs(offset - startedOffset) > 1 { startedAt = nil }
                    start(page)
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { offset = $1 }
            .onScrollPhaseChange { _, phase in if phase != .idle { startedAt = nil } }
            .task(id: startedAt) {
                guard startedAt != nil, (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                startedOffset = offset
            }
            .onChange(of: ideas.draft) { startedAt = nil }
        }
        .onChange(of: ideas.revision, initial: true) { ideas.drew(board) }
        .onDisappear { ideas.closed(board) }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(colors.foreground)
        .background(colors.background)
        .navigationTitle(asked == nil && !ideas.isRewording ? "Got an idea?" : "Your idea")
        // An answer comes in minutes, so every visit looks again.
        .task { await ideas.refresh() }
        .refreshable { await ideas.refresh() }
    }

    /// Goes to the news the board started at.
    private func start(_ page: ScrollViewProxy) {
        guard let startedAt else { return }
        page.scrollTo(IdeasNewsPlace(id: startedAt))
        guard startedOffset != nil else { return }
        // Where that leaves the page is known once it's laid out.
        startedOffset = nil
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            startedOffset = offset
        }
    }
}

private struct IdeasBoardList: View {
    let ideas: Ideas

    var body: some View {
        let sections = ideas.sections
        if ideas.isOpen {
            IdeasWriter(ideas: ideas)
        } else {
            Text("We're behind, so this is shut for now.")
        }
        // A Send that didn't go says so by itself. Sending again loads the page too.
        if ideas.needsLoad, ideas.failure != .send, !ideas.isSending {
            if ideas.didNotLoad, !ideas.isLoading {
                VStack(alignment: .leading, spacing: 8) {
                    IdeasProblem(text: IdeasText.didNotLoad)
                    OuroButton("Try again", variant: .soft) { Task { await ideas.refresh() } }
                }
            } else {
                OuroSpinner().frame(maxWidth: .infinity)
            }
        }
        if !sections.waiting.isEmpty {
            IdeasSection("Yours") { ForEach(sections.waiting) { IdeasMineRow(ideas: ideas, mine: $0, offersPhone: $0.id == toldAbout) } }
        }
        if !sections.arrived.isEmpty || !sections.new.isEmpty {
            IdeasSection("New in \(ideas.words.app)") {
                ForEach(sections.arrived) { IdeasMineRow(ideas: ideas, mine: $0) }
                ForEach(sections.new) { IdeasOtherRow(ideas: ideas, other: $0) }
            }
        }
        section("Being built", sections.building)
        section("Ideas", sections.ideas)
        if sections.isCut { Text("Start writing to find the rest.").font(.footnote).ideasQuiet() }
        if ideas.hasSomethingToTakeBack { IdeasTakeBack(ideas: ideas) }
        Color.clear.frame(height: 0).accessibilityHidden(true)
            .task(id: ideas.draft) {
                // Once the person pauses, so it isn't asked for every letter.
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                await ideas.find()
            }
    }

    /// "Tell me on my phone" is one switch for the whole app, so it's under the newest idea that's waiting and no other.
    private var toldAbout: String? { ideas.canAskPhone ? ideas.yours.first { $0.state != .in && $0.state != .no }?.id : nil }

    @ViewBuilder private func section(_ title: String, _ others: [IdeasOther]) -> some View {
        if !others.isEmpty {
            IdeasSection(title) { ForEach(others) { IdeasOtherRow(ideas: ideas, other: $0) } }
        }
    }
}

/// Where on the board an idea's news is, which is what the board starts at.
private struct IdeasNewsPlace: Hashable { let id: String }

/// The words that are an idea's news. They're read once their end has been on screen for a moment, and until then the
/// row in the app stays lit.
private struct IdeasNewsMark: ViewModifier {
    let ideas: Ideas
    let id: String
    let isNews: Bool
    @State private var isOnScreen = false
    @State private var place = UUID()

    func body(content: Content) -> some View {
        content
            // An idea with nothing to say but where it is still has a place somebody can look at.
            .frame(maxWidth: .infinity, minHeight: 1, alignment: .leading)
            .id(IdeasNewsPlace(id: id))
            .background(alignment: .bottom) {
                Color.clear.frame(height: 1).onScrollVisibilityChange { isOnScreen = $0 }
            }
            .onChange(of: isNews && isOnScreen) { _, shows in ideas.place(place, shows: shows ? id : nil) }
            .onDisappear { ideas.place(place, shows: nil) }
            .task(id: isNews && isOnScreen) {
                guard isNews, isOnScreen, (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                // Not this view's task: once it's read this one ends, and would stop the service from hearing.
                Task { await ideas.saw([id]) }
            }
    }
}

private struct IdeasSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of the person's own ideas: their paper, what came back, and what they can do about it.
private struct IdeasMineRow: View {
    let ideas: Ideas
    let mine: IdeasMine
    var offersPhone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            IdeasPinned(ideas: ideas, words: mine.words, drawing: ideas.drawing(mine.drawing), sticks: ideas.justSent == mine.id) {
                ideas.stuck(mine.id)
            }
            .padding(.bottom, IdeasPaper.clearance - 8)
            if let line = ideas.line(mine.line, mine.drawing) { Text(line).font(.subheadline).ideasQuiet() }
            VStack(alignment: .leading, spacing: 8) {
                if let says = IdeasText.back(mine, sent: ideas.sentHere.contains(mine.id) && ideas.isOpen ? ideas.words.sent : nil) { Text(says).fixedSize(horizontal: false, vertical: true) }
                if mine.state == .asked {
                    OuroButton("Is this what you meant?") { ideas.ask(mine.id) }
                } else if ideas.canShow(mine.id) {
                    OuroButton("Show me") { Task { await ideas.show(mine.id) } }
                }
            }
            // A question is read on its own page.
            .modifier(IdeasNewsMark(ideas: ideas, id: mine.id, isNews: mine.unseen && mine.state != .asked))
            if mine.state != .in {
                IdeasFlow {
                    if mine.canChange { OuroButton("Change my words", variant: .plain, size: .sm) { ideas.changeWords(mine.id) } }
                    OuroButton("Take it down", variant: .plain, size: .sm) { Task { await ideas.takeDown(mine.id) } }
                    if offersPhone {
                        OuroButton(IdeasText.tellMe, variant: .plain, size: .sm) { Task { await ideas.askPhone() } }
                    }
                }
            }
            if ideas.failure == .idea(mine.id), let problem = ideas.problem { IdeasProblem(text: problem) }
        }
        .disabled(ideas.busy.contains(mine.id))
        .accessibilityElement(children: .contain)
    }
}

/// Buttons side by side when they fit, and under each other when they don't.
private struct IdeasFlow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { content }
            VStack(alignment: .leading, spacing: 4) { content }
        }
    }
}

/// Somebody else's idea, or one of the app's own. Nothing on it says whose.
private struct IdeasOtherRow: View {
    let ideas: Ideas
    let other: IdeasOther
    @State private var isOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.ouroTouchTarget) private var touchTarget

    /// The reason for a no is always on the row; any other note waits for a tap.
    private var note: String? { other.place == .no ? nil : other.answer }
    private var showsNote: Bool { isOpen || ideas.isNews(other) }
    private var opens: Bool { (note != nil && !ideas.isNews(other)) || other.canReport }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if other.place == .idea, !typeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 12) { words; want }
            } else {
                words
                want
            }
            if let drawing = ideas.drawing(other.drawing), let alone = drawing.alone {
                IdeasPicture(ideas: ideas, name: alone, says: drawing.says, room: 110)
                    .foregroundStyle(IdeasPaper.ink)
                    .padding(10)
                    .ideasPaper()
                    .padding(.bottom, IdeasPaper.clearance - 8)
            }
            let status = IdeasText.status(other), said = showsNote ? note : nil
            if status != nil || said != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let status { Text(status).font(.subheadline).ideasQuiet().fixedSize(horizontal: false, vertical: true) }
                    if let said { Text(said).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                }
                .modifier(IdeasNewsMark(ideas: ideas, id: other.id, isNews: other.unseen))
            }
            if isOpen, other.canReport {
                OuroButton("Report this", variant: .plain, size: .sm) { Task { await ideas.report(other.id) } }
            }
            if ideas.canShow(other.id) {
                OuroButton("Show me", variant: .soft, size: .sm) { Task { await ideas.show(other.id) } }
                    .accessibilityLabel(IdeasText.name("Show me", other))
            }
            if ideas.failure == .idea(other.id), let problem = ideas.problem { IdeasProblem(text: problem) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var words: some View {
        let text = VStack(alignment: .leading, spacing: 4) {
            if let words = other.words { Text(words) }
            if let line = ideas.line(other.line, other.drawing) { Text(line).font(.subheadline).ideasQuiet() }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
        if opens {
            Button { isOpen.toggle() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    text
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).ideasQuiet().accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(IdeasText.reads(other))
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        } else {
            text
        }
    }

    @ViewBuilder private var want: some View {
        if other.canWant {
            let title = other.place == .building ? "Tell me when it's in" : "I want this"
            Group {
                if other.wanted {
                    OuroButton(title, systemImage: "checkmark", size: .sm) { press(false) }
                } else {
                    OuroButton(title, variant: .soft, size: .sm) { press(true) }
                }
            }
            .accessibilityLabel(IdeasText.name(title, other))
            .accessibilityAddTraits(other.wanted ? .isSelected : [])
        }
    }

    private func press(_ wanted: Bool) { Task { await ideas.want(other.id, wanted) } }
}

/// "Take back my ideas", which asks once more in place, because it can't be undone.
private struct IdeasTakeBack: View {
    let ideas: Ideas
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isAsking {
                Text("This takes down everything you've sent, and everything you said you want.").fixedSize(horizontal: false, vertical: true)
                IdeasFlow {
                    OuroButton("Take them back", tone: .destructive, size: .sm, role: .destructive) {
                        Task {
                            await ideas.takeAllBack()
                            if ideas.failure != .takeAllBack { isAsking = false }
                        }
                    }
                    OuroButton("Keep them", variant: .plain, size: .sm) { isAsking = false }
                }
            } else {
                OuroButton("Take back my ideas", variant: .plain, size: .sm) { isAsking = true }
            }
            if ideas.failure == .takeAllBack, let problem = ideas.problem { IdeasProblem(text: problem) }
        }
    }
}

/// "Is this what you meant?", with the drawing on the real screen, or one line when there's nothing to see.
private struct IdeasQuestionPage: View {
    let ideas: Ideas
    let mine: IdeasMine
    @State private var place = UUID()
    /// The drawing that has come, or whose words stand in for it because it never will.
    @State private var drawn: String?

    private var isWhole: Bool { ideas.drawing(mine.drawing).map { $0.screen == drawn } ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("We like it! Is this what you meant?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            IdeasPinned(ideas: ideas, words: mine.words)
            if let drawing = ideas.drawing(mine.drawing) {
                IdeasPicture(ideas: ideas, name: drawing.screen, says: drawing.says) { drawn = drawing.screen }
                    .frame(maxWidth: .infinity, maxHeight: 460)
            }
            if let line = ideas.line(mine.line, mine.drawing) { Text(line).fixedSize(horizontal: false, vertical: true) }
            VStack(alignment: .leading, spacing: 8) {
                if mine.state == .asked { OuroButton("Yes, that!", fullWidth: true) { Task { await ideas.yes(mine.id) } } }
                if mine.canChange { OuroButton("Change my words", variant: .soft, fullWidth: true) { ideas.changeWords(mine.id) } }
                OuroButton(ideas.others.isEmpty ? "Not now" : "See the other ideas", variant: .plain, fullWidth: true) { ideas.backToBoard() }
            }
            .disabled(ideas.busy.contains(mine.id))
            if ideas.failure == .idea(mine.id), let problem = ideas.problem { IdeasProblem(text: problem) }
        }
        .onChange(of: mine.id, initial: true) { ideas.place(place, shows: mine.id) }
        .onDisappear { ideas.place(place, shows: nil) }
        // The whole page is the question, so it's read once its drawing is there, however they leave it.
        .task(id: isWhole && mine.unseen && mine.state == .asked) {
            guard isWhole, mine.unseen, mine.state == .asked else { return }
            // Not this view's task: once it's read this one ends, and would stop the service from hearing.
            Task { await ideas.saw([mine.id]) }
        }
    }
}
