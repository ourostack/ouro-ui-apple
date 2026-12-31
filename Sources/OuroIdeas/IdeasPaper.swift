import ImageIO
import OuroHX
import SwiftUI

/// The bit of paper a person writes on. It is the same paper in every theme, so what they wrote always looks like theirs.
enum IdeasPaper {
    static let fill = Color(.sRGB, red: 1, green: 0.992, blue: 0.965)
    static let ink = Color(.sRGB, red: 0.173, green: 0.173, blue: 0.173)
    static let question = Color(.sRGB, red: 0.439, green: 0.416, blue: 0.376)
    static let pin = Color(.sRGB, red: 0.784, green: 0, blue: 0.118)
    static let corner: CGFloat = 3
    /// The least room between a paper and the words under it: its shadow ends before they start.
    static let clearance: CGFloat = 16

    static func question(_ contrast: ColorSchemeContrast) -> Color { OuroColor.readable(question, on: fill, contrast: contrast) }

    /// Handwriting, on every iPhone, iPad and Mac. It grows with the person's text size.
    static let writing = Font.custom("BradleyHandITCTT-Bold", size: 24, relativeTo: .title2)

    /// Pinned a little crooked. A wide paper turns less, so its low corner drops no further than a phone's does and
    /// keeps off the words under it.
    static func tilt(width: CGFloat) -> Angle {
        .radians(-min(0.7 * .pi / 180, 2.2 / max(width / 2, 1)))
    }
}

extension View {
    func ideasPaper() -> some View {
        background {
            RoundedRectangle(cornerRadius: IdeasPaper.corner, style: .continuous)
                .fill(IdeasPaper.fill)
                .shadow(color: .black.opacity(0.18), radius: 7, y: 3)
        }
    }

    /// Text that reads on the app's own page behind it.
    func ideasQuiet() -> some View { modifier(IdeasQuiet()) }
}

private struct IdeasQuiet: ViewModifier {
    @Environment(\.ouroColors) private var colors
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.foregroundStyle(OuroColor.readable(colors.mutedForeground, on: colors.background, contrast: contrast))
    }
}

/// Something that didn't go through, said where it happened.
struct IdeasProblem: View {
    let text: String
    @Environment(\.ouroColors) private var colors
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(OuroColor.readable(colors.destructive, on: colors.background, contrast: contrast))
            .fixedSize(horizontal: false, vertical: true)
            .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
}

/// A person's own words on their paper, pinned up, with the pencil drawing of them when there is one.
struct IdeasPinned: View {
    let ideas: Ideas
    let words: String
    var drawing: IdeasDrawing?
    /// It was just sent, so it swings into place once.
    var sticks = false
    var stuck: () -> Void = {}
    @State private var isUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(words)
                .font(IdeasPaper.writing)
                .foregroundStyle(IdeasPaper.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let drawing, let alone = drawing.alone {
                IdeasPicture(ideas: ideas, name: alone, says: drawing.says, room: 140)
                    // On the paper, whatever the theme around it.
                    .foregroundStyle(IdeasPaper.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 22, leading: 16, bottom: 16, trailing: 16))
        .ideasPaper()
        .overlay(alignment: .top) {
            Circle()
                .fill(IdeasPaper.pin.gradient)
                .frame(width: 13, height: 13)
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1.5)
                .offset(y: -4)
                .accessibilityHidden(true)
        }
        .visualEffect { [tossed = sticks && !isUp && !reduceMotion] paper, place in
            paper.rotationEffect(tossed ? .degrees(-7) : IdeasPaper.tilt(width: place.size.width), anchor: .top)
        }
        .scaleEffect(sticks && !isUp && !reduceMotion ? 1.06 : 1, anchor: .top)
        .accessibilityElement(children: .combine)
        .onAppear {
            guard sticks else { return }
            withOuroAnimation(.enter, reduceMotion: reduceMotion) { isUp = true }
            stuck()
        }
    }
}

/// A drawing's picture, from the app's own store. Until it comes, and if it never does, its words stand in.
struct IdeasPicture: View {
    let ideas: Ideas
    let name: String
    let says: String
    /// The height it has from the start and keeps, however wide the picture is and whether or not it comes, so nothing
    /// under it moves while somebody reads. Nil takes the picture's own height.
    var room: CGFloat?
    /// Called once the picture is there, or its words are.
    var done: () -> Void = {}
    @State private var picture: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(height: room)
                    .accessibilityElement()
                    .accessibilityLabel(says)
                    .accessibilityAddTraits(.isImage)
            } else if failed {
                Text(says)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: room)
            } else {
                Color.clear
                    .frame(height: room ?? 80)
                    .accessibilityElement()
                    .accessibilityLabel(says)
            }
        }
        .task(id: name) {
            let image = IdeasPictures.image(await ideas.picture(name))
            guard !Task.isCancelled else { return }
            picture = image
            failed = image == nil
            ideas.picturesDone += 1
            done()
        }
    }
}

enum IdeasPictures {
    static func image(_ data: Data?) -> CGImage? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// The picture and nothing else: a new JPEG at most `side` pixels long, without the place, date or camera the
    /// photo came with. Nil when it isn't a picture.
    static func plain(_ data: Data, side: Int = 1600) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary)
        else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
