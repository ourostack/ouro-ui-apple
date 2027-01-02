import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A question an app's own screen asks: ``OuroConfirmDialog``, open for as long as the screen says so.
package struct OuroQuestion: Equatable, Identifiable {
    package enum Answer { case confirm, close }
    /// How an answer arrived.
    package enum Press {
        /// A press of its button, by a pointer or a key.
        case button
        case escape
        case assistiveTechnology
    }

    package let id: [UInt8]
    let title: String
    let spokenTitle: String?
    let description: String?
    let confirmLabel: String
    let cancelLabel: String
    let tone: OuroTone
    let isBusy: Bool

    package init(id: [UInt8], title: String, spokenTitle: String?, description: String?, confirmLabel: String, cancelLabel: String?, tone: OuroTone, isBusy: Bool) {
        self.id = id
        self.title = title
        self.spokenTitle = spokenTitle
        self.description = description
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel ?? "Cancel"
        self.tone = tone
        self.isBusy = isBusy
    }
}

extension View {
    /// Asks `questions` over this view, the last on top. An answer is only told: a question stays until it isn't in the list.
    /// `landings` counts the times the app itself has moved focus, which then stays there when a question has gone.
    package func ouroQuestions(_ questions: [OuroQuestion], landings: Int, answered: @escaping @MainActor ([UInt8], OuroQuestion.Answer, OuroQuestion.Press) -> Void) -> some View {
        modifier(OuroQuestionsPresenter(questions: questions, landings: landings, answered: answered))
    }
}

private struct OuroQuestionsPresenter: ViewModifier {
    let questions: [OuroQuestion]
    let landings: Int
    let answered: @MainActor ([UInt8], OuroQuestion.Answer, OuroQuestion.Press) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var focus = OuroQuestionFocus()
    /// One for them all: which is on top is the screen's to say, not which opened last.
    @State private var surface = OuroOpenSurface()
    @State private var place: OuroQuestionPlace?
    /// How many times a question has opened on top.
    @State private var turn = 0

    func body(content: Content) -> some View {
        let top = questions.last?.id
        let _ = surface.close = { if let top { answered(top, .close, .escape) } }
        content
            .accessibilityHidden(top != nil)
            .overlay {
                ZStack {
                    if top != nil {
                        GeometryReader { area in
                            OuroQuestionProbe(at: area.frame(in: .global)) { if place != $0 { place = $0 } }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .ouroWindow(of: surface)
                        .transition(.identity)
                    }
                    ForEach(questions) { question in
                        OuroQuestionLayer(question: question, isTop: question.id == top, turn: turn, place: place, focusReturn: focus.returning(question.id),
                                          answered: { if focus.isOpen(question.id) { answered(question.id, $0, $1) } }, escape: { surface.escape() })
                            .transition(.opacity)
                            .onDisappear { focus.gone(question.id) }
                    }
                }
                .animation(OuroDialogMetrics.motion(reduceMotion: reduceMotion).animation, value: questions.map(\.id))
            }
            // The first change, as the screen appears, has the same questions before and after.
            .onChange(of: questions, initial: true) { before, now in changed(from: before == now ? [] : before, to: now) }
            #if !os(macOS)
            // A Mac's focus return sees for itself that focus has moved.
            .onChange(of: landings) { focus.stays() }
            #endif
            .transformPreference(OuroDialogOpenKey.self) { [isOpen = top != nil] open in open = open || isOpen }
            .sensoryFeedback(trigger: questions.map(\.id)) { before, now in
                guard let top = now.last, !before.contains(top), questions.last?.tone == .destructive else { return nil }
                return OuroHapticMoment.warned.sensoryFeedback
            }
    }

    private func changed(from before: [OuroQuestion], to now: [OuroQuestion]) {
        let old = before.map(\.id), new = now.map(\.id)
        if new.isEmpty {
            surface.closed()
        } else if new.contains(where: { !old.contains($0) }) {
            // On top of what the app has opened since the last one.
            surface.closed()
            surface.open()
        }
        focus.changed(from: old, to: new)
        guard let top = now.last else { return }
        if !old.contains(top.id) { turn += 1 }
        let words = top.description ?? ""
        switch focus.said.updateValue(words, forKey: top.id) {
        case nil: announce(top)
        case words: break
        default: if !words.isEmpty { OuroAnnounce.post(words, priority: .default) }
        }
    }

    private func announce(_ question: OuroQuestion) {
        #if os(macOS)
        // High, so focus arriving in the panel doesn't cut the title off. The description waits for it.
        for (index, words) in OuroDialogMetrics.announcements(title: question.spokenTitle ?? question.title, description: question.description).enumerated() {
            OuroAnnounce.post(words, priority: .high, queued: index > 0)
        }
        #else
        // VoiceOver moves to the title, reads it and stops there. What is said before it moves would be cut off.
        guard let words = question.description else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if focus.isTop(question.id) {
                OuroAnnounce.post(words, priority: .default, queued: true)
            } else {
                focus.said[question.id] = nil
            }
        }
        #endif
    }
}

/// Where focus goes back to from each question.
@MainActor private final class OuroQuestionFocus {
    private var returns: [[UInt8]: OuroFocusReturn] = [:]
    /// The questions that are on their way out, in the order they left.
    private var leaving: [[UInt8]] = []
    private var open: [[UInt8]] = []
    /// The description each open question was last announced with. One that has only been under another isn't here yet.
    var said: [[UInt8]: String] = [:]

    func isOpen(_ id: [UInt8]) -> Bool { open.contains(id) }
    func isTop(_ id: [UInt8]) -> Bool { open.last == id }

    func returning(_ id: [UInt8]) -> OuroFocusReturn {
        if let known = returns[id] { return known }
        let new = OuroFocusReturn()
        returns[id] = new
        return new
    }

    func changed(from old: [[UInt8]], to new: [[UInt8]]) {
        open = new
        let opened = new.filter { !old.contains($0) }
        // One that goes from under another leaves that one its opener. Of those that go from the top, only the lowest was opened
        // by something that is still there.
        var last: OuroFocusReturn?
        for (index, id) in old.enumerated() where !new.contains(id) {
            leaving.append(id)
            said[id] = nil
            #if os(macOS)
            returning(id).leave()
            #endif
            if let above = old[index...].first(where: new.contains) {
                returning(above).take(from: returning(id))
            } else if last == nil {
                last = returning(id)
            } else {
                returning(id).forget()
            }
        }
        for (index, id) in opened.enumerated() {
            let isBack = leaving.contains(id)
            leaving.removeAll { $0 == id }
            if let above = new.drop(while: { $0 != id }).first(where: old.contains) {
                returning(id).take(from: returning(above))
            } else if index == 0 {
                if let last {
                    returning(id).take(from: last)
                } else if isBack {
                    // It still knows what opened it.
                } else if let fading = leaving.last {
                    // Focus is still in that one, or nowhere, and what opened it opened this too.
                    returning(id).take(from: returning(fading))
                } else {
                    returning(id).remember()
                }
            }
        }
        #if os(macOS)
        if let top = opened.last, top == new.last { returning(top).enter() }
        #endif
    }

    /// Leaves focus where the app has just put it.
    func stays() { leaving.forEach { returning($0).forget() } }

    /// Gives focus back once a question is no longer on the screen: to what opened it, or else to the question under it.
    func gone(_ id: [UInt8]) {
        guard leaving.contains(id), let gone = returns.removeValue(forKey: id) else { return }
        leaving.removeAll { $0 == id }
        gone.restore()
        #if os(macOS)
        if let top = open.last { returning(top).enter() }
        #endif
    }
}

private struct OuroQuestionLayer: View {
    let question: OuroQuestion
    let isTop: Bool
    let turn: Int
    let place: OuroQuestionPlace?
    let focusReturn: OuroFocusReturn
    let answered: (OuroQuestion.Answer, OuroQuestion.Press) -> Void
    let escape: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.opacity(OuroDialogMetrics.scrimOpacity(scheme: scheme))
                .ignoresSafeArea()
                .padding(place?.insets(to: place?.window, direction) ?? EdgeInsets())
                .contentShape(Rectangle())
                .accessibilityHidden(true)
            GeometryReader { room in
                // All of it scrolls when it's taller than its room, so every word and both buttons can be reached.
                ScrollView {
                    OuroQuestionPanel(question: question, isTop: isTop, turn: turn, answered: answered, escape: escape)
                        #if os(macOS)
                        .environment(\.ouroFocusEdges, focusReturn.edges)
                        #endif
                        .padding(OuroDialogMetrics.margin)
                        .frame(maxWidth: .infinity, minHeight: room.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
            }
            .padding(place?.insets(to: place?.room, direction) ?? EdgeInsets())
            .transition(OuroDialogMetrics.transition(reduceMotion: reduceMotion))
        }
        .onKeyPress(.escape) {
            guard isTop else { return .ignored }
            escape()
            return .handled
        }
        .accessibilityAction(.escape) { answered(.close, .assistiveTechnology) }
        .allowsHitTesting(isTop)
        .accessibilityHidden(!isTop)
    }
}

private struct OuroQuestionPanel: View {
    let question: OuroQuestion
    let isTop: Bool
    let turn: Int
    let answered: (OuroQuestion.Answer, OuroQuestion.Press) -> Void
    let escape: () -> Void
    @FocusState private var cancelFocused: Bool

    var body: some View {
        dialog
            .environment(\.ouroBusyKeepsFocus, true)
            // Cancel has focus when it opens, so Return never confirms by accident.
            .onAppear { cancelFocused = isTop }
            #if !os(macOS)
            .onChange(of: isTop) { _, isTop in cancelFocused = isTop }
            // One that comes back while it's fading out never appears again.
            .onChange(of: turn) { if isTop { cancelFocused = true } }
            #endif
    }

    private var dialog: some View {
        var dialog = OuroDialog(question.title, description: question.description) {
            EmptyView()
        } actions: {
            OuroButton(question.cancelLabel, tone: .secondary, variant: .outline) { answered(.close, .button) }
                .accessibilityAction { answered(.close, .assistiveTechnology) }
                .focused($cancelFocused)
            OuroButton(question.confirmLabel, tone: question.tone, loading: question.isBusy, loadingLabel: "\(question.confirmLabel), in progress") { answered(.confirm, .button) }
                .accessibilityAction { if !question.isBusy { answered(.confirm, .assistiveTechnology) } }
        }
        dialog.spokenTitle = question.spokenTitle
        // Only the one on top hears Escape.
        dialog.onEscape = isTop ? escape : nil
        return dialog
    }
}

/// Where a question goes: over the whole window, however small the screen it belongs to is drawn.
struct OuroQuestionPlace: Equatable {
    /// The size of what the question is asked over.
    let area: CGSize
    /// The window, or the sheet it is in, from that area's top left corner.
    let window: CGRect
    /// The same without its safe areas and the keyboard, when the area itself has no room for a question.
    let room: CGRect?

    init(area: CGSize, window: CGRect, safe: CGRect) {
        self.area = area
        self.window = window
        room = area.width >= 280 && area.height >= 300 ? nil : safe
    }

    /// How far in from the area's edges `rect` is, which is less than 0 where it reaches past them.
    func insets(to rect: CGRect?, _ direction: LayoutDirection) -> EdgeInsets {
        guard let rect else { return EdgeInsets() }
        let left = rect.minX, right = area.width - rect.maxX
        return EdgeInsets(top: rect.minY, leading: direction == .leftToRight ? left : right, bottom: area.height - rect.maxY,
                          trailing: direction == .leftToRight ? right : left)
    }
}

#if canImport(UIKit)
private struct OuroQuestionProbe: UIViewRepresentable {
    /// Where the area is. It measures again when this changes.
    let at: CGRect
    let measured: (OuroQuestionPlace) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.measured = measured
        view.setNeedsLayout()
    }

    final class Probe: UIView {
        var measured: ((OuroQuestionPlace) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // SwiftUI is still laying the screen out.
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        private func measure() {
            guard let window else { return }
            var around: UIResponder? = self
            while let now = around, !(now is UIViewController) { around = now.next }
            var controller = around as? UIViewController
            while let parent = controller?.parent { controller = parent }
            let whole: UIView = controller?.viewIfLoaded ?? window
            var safe = whole.bounds.inset(by: whole.safeAreaInsets)
            let keyboard = whole.keyboardLayoutGuide.layoutFrame
            if keyboard.height > 0, keyboard.minY > safe.minY { safe.size.height = min(safe.maxY, keyboard.minY) - safe.minY }
            measured?(OuroQuestionPlace(area: bounds.size, window: convert(whole.bounds, from: whole), safe: convert(safe, from: whole)))
        }
    }
}
#elseif os(macOS)
private struct OuroQuestionProbe: NSViewRepresentable {
    /// Where the area is. It measures again when this changes.
    let at: CGRect
    let measured: (OuroQuestionPlace) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        view.measured = measured
        view.needsLayout = true
    }

    final class Probe: NSView {
        var measured: ((OuroQuestionPlace) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            // SwiftUI is still laying the screen out.
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        private func measure() {
            guard let whole = window?.contentView else { return }
            measured?(OuroQuestionPlace(area: bounds.size, window: convert(whole.bounds, from: whole), safe: convert(whole.safeAreaRect, from: whole)))
        }
    }
}
#endif
