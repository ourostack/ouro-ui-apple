import Foundation
import OuroHX
public import SwiftUI

/// The place in the app where a finished idea is. Wrap the thing itself, and give the place the name the service knows it by:
///
/// ```swift
/// IdeasSpot("wheel.brick", ideas) { BrickWedge() }
/// ```
///
/// When the person who asked for it is taken there, the pencil drawing colours in and their words hang under it in a
/// frame until they leave. "Show me" on the board takes them there again. Everybody else gets one line under the newest thing in the app, and nothing under anything else. It
/// never covers the thing.
public struct IdeasSpot<Thing: View>: View {
    private let spot: String
    private let ideas: Ideas?
    private let thing: Thing

    public init(_ spot: String, _ ideas: Ideas?, @ViewBuilder thing: () -> Thing) {
        self.spot = spot
        self.ideas = ideas
        self.thing = thing()
    }

    public var body: some View {
        VStack(spacing: 12) {
            // Always the same view around the app's own, so nothing it holds is lost when somebody arrives or leaves.
            thing.modifier(IdeasColouringIn(ideas: ideas, landing: ideas?.landing.flatMap { $0.spot == spot ? $0 : nil }))
            IdeasSpotCaption(spot, ideas)
        }
    }
}

/// What goes under a finished thing, on its own, for a place whose thing can't be wrapped in an ``IdeasSpot``.
///
/// On a page that doesn't scroll, give it the height you can spare. A big frame becomes two lines when it wouldn't fit:
///
/// ```swift
/// IdeasSpotCaption("wheel.brick", ideas).frame(maxHeight: 60)
/// ```
public struct IdeasSpotCaption: View {
    private let spot: String
    private let ideas: Ideas?

    public init(_ spot: String, _ ideas: Ideas?) {
        self.spot = spot
        self.ideas = ideas
    }

    public var body: some View {
        if let ideas {
            if let landing = ideas.landing, landing.spot == spot {
                IdeasFrame(ideas: ideas, landing: landing).meets(.landing(visit: ideas.visit), ideas)
            } else if let new = ideas.page?.new, new.spot == spot {
                Text("New: \(new.name)").font(.footnote).ideasQuiet()
                    .meets(.new(id: new.id), ideas)
            }
        }
    }
}

private extension View {
    /// Tells `ideas` when this caption is on screen.
    func meets(_ caption: Ideas.Caption, _ ideas: Ideas) -> some View {
        background {
            IdeasMeeting(caption: caption, ideas: ideas)
                // A new visit, or another person's board, starts again.
                .id(caption).id(ObjectIdentifier(ideas))
        }
    }
}

private struct IdeasMeeting: View {
    let caption: Ideas.Caption
    let ideas: Ideas
    @State private var isInView = false

    var body: some View {
        IdeasOnScreen(isInView: isInView) { ideas.caption(caption, $0, isOnScreen: $1, isInView: $2) }
            .frame(width: 1, height: 1).allowsHitTesting(false).accessibilityHidden(true)
            .onGeometryChange(for: Bool.self) { spot in
                // Nil on a page that doesn't scroll that way.
                [Axis.vertical, .horizontal].allSatisfy { axis in
                    spot.bounds(of: .scrollView(axis: axis)).map { $0.intersects(spot.frame(in: .local)) } ?? true
                }
            } action: { isInView = $0 }
    }
}

/// Says when it comes on screen and when it goes. SwiftUI's own `onAppear` runs for a view that's added to a tab
/// nobody is looking at, and not again when they get there. A view is in a window only while its page is in front.
private struct IdeasOnScreen {
    /// A view scrolled out of view is in the window all the same.
    let isInView: Bool
    let changed: @MainActor (_ copy: UUID, _ isOnScreen: Bool, _ isInView: Bool) -> Void
}

#if canImport(UIKit)
extension IdeasOnScreen: UIViewRepresentable {
    final class Probe: UIView {
        let copy = UUID()
        var changed: (@MainActor (UUID, Bool, Bool) -> Void)?
        var isInView = false {
            didSet { if isInView != oldValue { tell() } }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            tell()
        }

        private func tell() { changed?(copy, window != nil, isInView) }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.changed = changed
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) { probe.isInView = isInView }
}
#elseif os(macOS)
extension IdeasOnScreen: NSViewRepresentable {
    final class Probe: NSView {
        let copy = UUID()
        var changed: (@MainActor (UUID, Bool, Bool) -> Void)?
        var isInView = false {
            didSet { if isInView != oldValue { tell() } }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tell()
        }

        private func tell() { changed?(copy, window != nil, isInView) }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.changed = changed
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) { probe.isInView = isInView }
}
#endif

/// The pencil drawing over the thing, which then colours in.
private struct IdeasColouringIn: ViewModifier {
    let ideas: Ideas?
    let landing: Ideas.Landing?
    @State private var picture: CGImage?
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .saturation(isPencil ? 0 : 1)
            .opacity(isPencil ? 0 : 1)
            .overlay {
                if let picture, !reduceMotion {
                    Image(decorative: picture, scale: 1).resizable().scaledToFit().opacity(isIn ? 0 : 1).allowsHitTesting(false)
                }
            }
            .task(id: landing == nil ? nil : ideas?.visit) {
                picture = nil
                isIn = false
                guard !reduceMotion, let ideas, !ideas.hasColouredIn, let pencil = landing?.drawing?.alone,
                      let image = IdeasPictures.image(await ideas.picture(pencil)), !Task.isCancelled else { return }
                let visit = ideas.visit
                picture = image
                guard (try? await Task.sleep(for: .seconds(0.9))) != nil else {
                    // They left before it coloured in. The thing itself is there when they come back.
                    if ideas.visit == visit { picture = nil }
                    return
                }
                withAnimation(.easeInOut(duration: 0.9)) { isIn = true }
                ideas.colouredIn(on: visit)
            }
    }

    /// Only while there's a drawing to look at, so a slow or missing picture never hides the thing.
    private var isPencil: Bool { picture != nil && !isIn && !reduceMotion }
}

/// The person's words in a frame that says it was their idea, or two lines where the page has no room for one.
private struct IdeasFrame: View {
    let ideas: Ideas
    let landing: Ideas.Landing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if landing.isYours, ideas.parts.contains(.frame), let words = landing.words {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 10) {
                    framed(words)
                    Text(title).font(.headline)
                }
                short(words)
                    .foregroundStyle(IdeasPaper.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(IdeasPaper.fill)
                    .border(Self.wood, width: 3)
                short(words)
            }
            // The same whichever is shown, and never cut.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(words), \(title)")
            .accessibilityAddTraits(.isStaticText)
        } else {
            Text(title).font(.headline)
        }
    }

    private static let wood = Color(.sRGB, red: 0.541, green: 0.353, blue: 0.204)
    private var title: String { landing.isYours ? "Your idea" : "You wanted this too" }

    private func framed(_ words: String) -> some View {
        Text(words)
            .font(IdeasPaper.writing)
            .foregroundStyle(IdeasPaper.ink)
            .multilineTextAlignment(.center)
            // All of it is on the board. An idea can be 2,000 letters, and this goes under something they came to see.
            .lineLimit(typeSize.isAccessibilitySize ? 10 : 5)
            .padding(16)
            .background(IdeasPaper.fill)
            .padding(9)
            .background(Self.wood)
            .border(Color(.sRGB, red: 0.373, green: 0.231, blue: 0.122), width: 1)
            // One shadow for the whole frame, or the words get one each.
            .compositingGroup()
            .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
    }

    private func short(_ words: String) -> some View {
        Text("\(Text(title).bold()): \(words.split(whereSeparator: \.isWhitespace).joined(separator: " "))")
            .font(.footnote)
            .multilineTextAlignment(.center)
            .lineLimit(2)
    }
}
