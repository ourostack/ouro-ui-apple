import OSLog
public import SwiftUI
import OuroHX
#if canImport(UIKit)
import UIKit
#endif

/// Preview: one of an app's own parts on a screen, and everything it needs to draw itself.
///
/// One in a pressable `Screen.Item` keeps a tap from the row. Give it `.allowsHitTesting(false)` when it only shows something.
public struct OuroScreenPartContent {
    /// The part's id, its props just as the app sent them, and its children.
    public let node: ComposedNode
    /// Its children, drawn. Put it where they go.
    public let children: OuroScreenChildren
    let send: @MainActor (OuroScreenEvent) -> Void

    /// Tells the app what a person did to this part: one of its declared events, with every field the event has.
    @MainActor public func emit(_ event: String, _ value: A2UIObject? = nil, origin: A2UIPressOrigin? = nil) {
        send(OuroScreenEvent(id: node.id, event: event, value: value, origin: origin))
    }
}

/// How an app draws one of its own parts, for ``OuroScreen``'s `components`.
public struct OuroScreenComponent {
    let draw: @MainActor (OuroScreenPartContent) -> AnyView

    public init<Content: View>(@ViewBuilder _ content: @escaping @MainActor (OuroScreenPartContent) -> Content) {
        draw = { AnyView(content($0)) }
    }
}

/// Preview: draws an app's own screen from a tree its shared code made, so one description of a screen draws on iPhone,
/// Android and the web. It can change without notice until an app has shipped with it on all three. Web's `OuroScreen`.
///
/// Use ``ComposedSurface`` for a card an agent sends: an agent's card can't hold a screen's parts.
///
/// ```swift
/// OuroScreen(tree) { event in
///     try await brain.answer(event)   // the next tree
/// } onProblems: { problems in
///     log(problems)
/// }
/// ```
///
/// The tree is checked before it draws. One with problems doesn't: the last good one stays, and `onProblems` is told why.
/// What a person did is given to `onEvent` one event at a time, and only if it still counts against the newest tree:
/// a second tap on a button the first one turned off doesn't, nor does a tap on an `exact` button that has changed since.
///
/// What a person types in a `Screen.TextField` shows at once, and the app is told after a pause, as the field leaves the screen, and
/// before it is told anything else. Send `edit` back with the `text` that answers it, so a late answer never undoes newer typing.
///
/// Parts are told apart by id. Inside the same parent a part keeps its state wherever the tree moves it, and a
/// `Screen.Button`, a `Screen.TextField` or a `Screen.Item` keeps focus wherever it goes. SwiftUI starts an app's own part afresh when it moves to another parent,
/// or between a `Screen.Item`'s media, content and actions, so keep what has to outlast that in the tree.
public struct OuroScreen: View {
    let input: OuroScreenInput
    let components: [String: OuroScreenComponent]
    let onEvent: @MainActor (OuroScreenEvent) async throws -> ComposedNode
    let onProblems: @MainActor ([ComposedTreeProblem]) -> Void
    let onError: (@MainActor (any Error) -> Void)?
    @State private var run = OuroScreenRun()
    @State private var presence = OuroScreenRun.Presence()
    @State private var words = OuroScreenWords()

    /// - Parameters:
    ///   - tree: the screen. Publish another and it draws instead.
    ///   - catalog: what the screen may hold: give it your own parts' declarations.
    ///   - components: how your own parts draw, by name, such as `App.Wheel`.
    ///   - onEvent: what a person did. Return the next tree, or the same one when nothing changed.
    ///   - onProblems: why a tree you published or returned didn't draw.
    ///   - onError: what `onEvent` threw. Left out, it goes to the log. The screen stays, and so do the next events.
    public init(_ tree: ComposedNode, catalog: OuroScreenCatalog = OuroScreenCatalog(), components: [String: OuroScreenComponent] = [:],
                onEvent: @escaping @MainActor (OuroScreenEvent) async throws -> ComposedNode,
                onProblems: @escaping @MainActor ([ComposedTreeProblem]) -> Void,
                onError: (@MainActor (any Error) -> Void)? = nil) {
        input = OuroScreenInput(tree: tree, catalog: catalog, parts: Set(components.keys))
        self.components = components
        self.onEvent = onEvent
        self.onProblems = onProblems
        self.onError = onError
    }

    public var body: some View {
        let _ = run.belongs(to: presence)
        let _ = run.listen(onEvent: onEvent, onProblems: onProblems, onError: onError)
        let shown = run.settled(input).shown
        ZStack {
            if let shown {
                OuroScreenDrawing(tree: shown.tree, components: components, words: words, answers: run.answers) { [run] in run.send($0, drawn: shown.tree) }
            }
        }
        .onChange(of: input, initial: true) { _, now in run.publish(now) }
        #if canImport(UIKit)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in words.tellBeforeOthers() }
        #endif
    }
}

/// What a screen is drawn from.
struct OuroScreenInput: Equatable {
    let tree: ComposedNode
    let catalog: OuroScreenCatalog
    /// The app's own parts that have something to draw them.
    let parts: Set<String>

    /// Why a tree can't draw here, or an empty list when it can.
    func problems(_ tree: ComposedNode) -> [ComposedTreeProblem] {
        let found = catalog.treeProblems(tree.json)
        return found.isEmpty ? tree.undrawn(by: parts) : found
    }
}

extension A2UINode {
    /// The app's own parts in this tree that nothing here draws.
    package func undrawn(by parts: Set<String>, at path: String = "") -> [ComposedTreeProblem] {
        let own = component.hasPrefix("App.") && !parts.contains(component)
            ? [ComposedTreeProblem(path: "\(path)/component", message: "\(component) needs a component in OuroScreen's components map.")] : []
        return own + children.enumerated().flatMap { $1.undrawn(by: parts, at: "\(path)/children/\($0)") }
    }
}

/// A screen's trees and the events waiting on them.
@MainActor @Observable final class OuroScreenRun {
    /// What is on the screen, and what events are checked against.
    struct Shown: Equatable {
        let tree: ComposedNode
        let catalog: OuroScreenCatalog
    }

    /// Lives as long as the screen does.
    final class Presence {}

    private struct Waiting {
        let event: OuroScreenEvent
        let drawn: ComposedNode
        /// What a person typed, which counts even once the screen has gone. So it keeps the run until its turn.
        let typedIn: OuroScreenRun?
        var isRefused = false
    }

    private(set) var shown: Shown?
    @ObservationIgnored let answers = OuroScreenAnswers()
    @ObservationIgnored private var input: OuroScreenInput?
    /// The good tree the app last published. The one on screen can be its answer to an event since.
    @ObservationIgnored private var published: ComposedNode?
    /// Every tree the app has published since the event being answered was handed over.
    @ObservationIgnored private var publishedMeanwhile: [ComposedNode] = []
    @ObservationIgnored private var waiting: [Waiting] = []
    @ObservationIgnored private var isAnswering = false
    /// What was last typed in each field the app was told of, by id.
    @ObservationIgnored private var lastWords: [[UInt8]: A2UIObject] = [:]
    /// Nil until the screen is drawn, and once it has gone.
    @ObservationIgnored private weak var presence: Presence?
    @ObservationIgnored private var wasThere = false
    @ObservationIgnored private var told: [ComposedTreeProblem] = []
    @ObservationIgnored private var onEvent: (@MainActor (OuroScreenEvent) async throws -> ComposedNode)?
    @ObservationIgnored private var onProblems: @MainActor ([ComposedTreeProblem]) -> Void = { _ in }
    @ObservationIgnored private var onError: (@MainActor (any Error) -> Void)?

    func listen(onEvent: @escaping @MainActor (OuroScreenEvent) async throws -> ComposedNode,
                onProblems: @escaping @MainActor ([ComposedTreeProblem]) -> Void, onError: (@MainActor (any Error) -> Void)?) {
        self.onEvent = onEvent
        self.onProblems = onProblems
        self.onError = onError
    }

    func belongs(to presence: Presence) { (self.presence, wasThere) = (presence, true) }
    private var hasGone: Bool { wasThere && presence == nil }

    /// What to draw for this input, whether that is the tree it publishes, and what is wrong. It changes nothing, so the
    /// view can draw a new tree before ``publish(_:)`` has taken it in.
    func settled(_ new: OuroScreenInput) -> (shown: Shown?, isPublished: Bool, problems: [ComposedTreeProblem]) {
        if new == input { return (shown, false, told) }
        let problems = new.problems(new.tree)
        let fits = shown.map { new.problems($0.tree) } ?? []
        if problems.isEmpty, new.tree != input?.tree || new.tree != published || shown == nil || !fits.isEmpty {
            // An answer that the new catalog or parts can't draw gives way to the published tree, and the app is told why.
            return (Shown(tree: new.tree, catalog: new.catalog), true, new.tree == input?.tree ? fits : [])
        }
        return (shown.map { fits.isEmpty ? Shown(tree: $0.tree, catalog: new.catalog) : $0 }, false, problems)
    }

    /// Takes in what the app publishes now. The answer to an event stays on the screen until the app publishes another tree.
    func publish(_ new: OuroScreenInput) {
        let next = settled(new)
        guard new != input else { return }
        if new.tree != input?.tree { publishedMeanwhile.append(new.tree) }
        input = new
        if next.isPublished { published = new.tree }
        if let shown = next.shown, shown != self.shown { show(shown) }
        // By what they say, so an app that draws again when it is told isn't told again.
        if next.problems.isEmpty { told = [] } else if next.problems != told { tell(next.problems) }
    }

    /// A person did something to what was drawn from `drawn`.
    func send(_ event: OuroScreenEvent, drawn: ComposedNode) {
        let isTyped = drawn.part(event.id).flatMap { shown?.catalog.part($0.component) }?.isTyping(event.event) == true
        waiting.append(Waiting(event: event, drawn: drawn, typedIn: isTyped ? self : nil))
        guard !isAnswering else { return }
        isAnswering = true
        // It holds this only between events, so what still waits is dropped once the screen has gone, but for what was typed.
        Task { [weak self] in
            while let (event, tree, handle) = self?.next() {
                do {
                    let answer = try await handle(event)
                    self?.take(answer, to: tree)
                } catch {
                    self?.fail(error)
                }
                self?.answers.settle(event.id)
            }
        }
    }

    /// The next event that still counts, the tree it was checked against, and the app's handler.
    private func next() -> (OuroScreenEvent, ComposedNode, @MainActor (OuroScreenEvent) async throws -> ComposedNode)? {
        while !waiting.isEmpty {
            let item = waiting.removeFirst()
            guard let shown, let onEvent, !item.isRefused, counts(item, on: shown) else {
                answers.settle(item.event.id)
                continue
            }
            publishedMeanwhile = []
            return (item.event, shown.tree, onEvent)
        }
        isAnswering = false
        return nil
    }

    private func counts(_ item: Waiting, on shown: Shown) -> Bool {
        guard item.typedIn != nil else { return !hasGone && shown.catalog.eventProblems(item.event, on: shown.tree, drawn: item.drawn).isEmpty }
        // A field that has gone is checked against the last tree that had it. An id can move on to another kind of part.
        let id = bytes(item.event.id), now = shown.tree.part(item.event.id), isHere = now?.component == item.drawn.part(item.event.id)?.component
        // The same words go twice when a person types and presses while the app is busy. The app has them once its tree says so.
        let isAnswered = !isHere || now?.text("edit") == item.event.value?["edit"]?.number.map { String(Int($0)) }
        if isAnswered, item.event.value == lastWords[id] { return false }
        guard shown.catalog.eventProblems(item.event, on: isHere ? shown.tree : item.drawn, drawn: item.drawn).isEmpty else { return false }
        lastWords[id] = item.event.value
        return true
    }

    private func take(_ answer: ComposedNode, to started: ComposedNode) {
        guard let input, !hasGone else { return }
        let problems = input.problems(answer)
        if !problems.isEmpty { return tell(problems) }
        // The one it started from, or one the app published meanwhile: the app has gone on to another since.
        if answer != input.tree, answer == started || publishedMeanwhile.contains(answer) { return }
        told = []
        show(Shown(tree: answer, catalog: input.catalog))
    }

    private func fail(_ error: any Error) {
        if let onError { onError(error) } else { Logger(subsystem: "bot.ouroboros.ui", category: "OuroScreen").error("onEvent threw: \(String(describing: error), privacy: .private)") }
    }

    /// Checks events against this from now on. What waits on something `exact` is refused if that isn't as the person saw
    /// it in any tree on the way, even if a later one puts it back.
    private func show(_ next: Shown) {
        // A field that comes back numbers its edits from the start again.
        for key in lastWords.keys {
            let id = String(decoding: key, as: UTF8.self)
            if next.tree.part(id) != nil, shown?.tree.part(id) == nil { lastWords[key] = nil }
        }
        shown = next
        for i in waiting.indices where !waiting[i].isRefused && waiting[i].typedIn == nil {
            let (event, drawn) = (waiting[i].event, waiting[i].drawn)
            waiting[i].isRefused = [next.tree, drawn].contains { next.catalog.isHeldExact(event.id, in: $0) }
                && !next.catalog.eventProblems(event, on: next.tree, drawn: drawn).isEmpty
        }
    }

    private func tell(_ problems: [ComposedTreeProblem]) {
        told = problems
        onProblems(problems)
    }
}
