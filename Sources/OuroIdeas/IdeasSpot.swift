import OuroHX
public import SwiftUI

/// The place in the app where a finished idea is. Wrap the thing itself, and give the place the name the service knows it by:
///
/// ```swift
/// IdeasSpot("wheel.brick", ideas) { BrickWedge() }
/// ```
///
/// When the person who asked for it is taken there, the pencil drawing colours in and their words hang under it in a
/// frame, once. Everybody else gets one line under the newest thing in the app, and nothing under anything else. It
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
            if let ideas, let landing = ideas.landing, landing.spot == spot, let alone = landing.drawing?.alone {
                IdeasColouringIn(ideas: ideas, pencil: alone, thing: thing).id(landing.id)
            } else {
                thing
            }
            IdeasSpotCaption(spot, ideas)
        }
    }
}

/// What goes under a finished thing, on its own, for a place whose thing can't be wrapped in an ``IdeasSpot``.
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
                IdeasFrame(ideas: ideas, landing: landing).onDisappear { ideas.left(spot) }
            } else if let new = ideas.page?.new, new.spot == spot {
                Text("New: \(new.name)").font(.footnote).ideasQuiet()
            }
        }
    }
}

/// The pencil drawing over the thing, which then colours in.
private struct IdeasColouringIn<Thing: View>: View {
    let ideas: Ideas
    let pencil: String
    let thing: Thing
    @State private var picture: CGImage?
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        thing
            .saturation(isPencil ? 0 : 1)
            .opacity(isPencil ? 0 : 1)
            .overlay {
                if let picture, !reduceMotion {
                    Image(decorative: picture, scale: 1).resizable().scaledToFit().opacity(isIn ? 0 : 1).allowsHitTesting(false)
                }
            }
            .task {
                guard !reduceMotion, let image = IdeasPictures.image(await ideas.picture(pencil)) else { return }
                picture = image
                try? await Task.sleep(for: .seconds(0.9))
                withAnimation(.easeInOut(duration: 0.9)) { isIn = true }
            }
    }

    /// Only while there's a drawing to look at, so a slow or missing picture never hides the thing.
    private var isPencil: Bool { picture != nil && !isIn && !reduceMotion }
}

/// The person's words in a frame that says it was their idea.
private struct IdeasFrame: View {
    let ideas: Ideas
    let landing: Ideas.Landing

    var body: some View {
        VStack(spacing: 10) {
            if landing.isYours, ideas.parts.contains(.frame), let words = landing.words {
                Text(words)
                    .font(IdeasPaper.writing)
                    .foregroundStyle(IdeasPaper.ink)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .background(IdeasPaper.fill)
                    .padding(9)
                    .background(Color(.sRGB, red: 0.541, green: 0.353, blue: 0.204))
                    .border(Color(.sRGB, red: 0.373, green: 0.231, blue: 0.122), width: 1)
                    .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
            }
            Text(landing.isYours ? "Your idea" : "You wanted this, and it's in").font(.headline)
        }
        .accessibilityElement(children: .combine)
    }
}
