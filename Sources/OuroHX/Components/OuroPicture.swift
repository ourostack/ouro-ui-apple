public import SwiftUI

/// Metrics every ``OuroPicture`` shares, as data.
public enum OuroPictureMetrics {
    /// Its square's side at the standard text size, where nothing gives it another. It grows with body text.
    public static let text: CGFloat = 26
    /// The corner of its paper, as a share of its side.
    public static let paperCorner: CGFloat = 0.2
    /// The emoji's point size as a share of the side. What Apple draws is about as big as that, with empty space around it.
    static let emoji: CGFloat = 0.9
    /// The place its text gets as a share of the side, so that empty space never makes the emoji smaller.
    static let emojiPlace: CGFloat = 1.4
}

extension EnvironmentValues {
    /// Whether a picture takes the size of the place it is in, such as a row's picture, in place of its own.
    @Entry package var ouroPictureFillsItsPlace = false
}

/// Ouro HX's picture: a small one from the app's own files, with an emoji in its place until it is there, web's `Picture`.
///
/// ```swift
/// OuroPicture("A drawing from Sam", image: drawing, emoji: "👀", paper: Color(red: 0.96, green: 0.90, blue: 0.82))
/// ```
///
/// The emoji takes the same square, so nothing moves when the picture replaces it. The picture is scaled to fit and never
/// cropped. It is 26 points and grows with body text; as an ``OuroItem``'s media of size `sm`, `md` or `lg` it takes that size.
/// VoiceOver reads its label as an image's, whichever of the two shows, and nothing in an item's icon tile.
public struct OuroPicture: View {
    let label: String
    let image: OuroPictureImage?
    let emoji: String
    let paper: Color?
    @Environment(\.ouroPictureFillsItsPlace) private var fillsItsPlace
    @ScaledMetric(relativeTo: .body) private var side = OuroPictureMetrics.text

    /// - Parameters:
    ///   - label: What it shows, in words. It is only spoken.
    ///   - image: The picture. Nil shows the emoji.
    ///   - emoji: One emoji.
    ///   - paper: What is behind the picture, the same in light and dark. Give it to a drawing, whose ink could be the same
    ///     colour as the page. It never shows behind the emoji.
    public init(_ label: String, image: OuroPictureImage?, emoji: String, paper: Color? = nil) {
        OuroAccessibleName.check(label, as: "OuroPicture's label")
        self.label = label
        self.image = image
        self.emoji = emoji
        self.paper = paper
    }

    public var body: some View {
        Group {
            if fillsItsPlace {
                GeometryReader { place in
                    square(min(place.size.width, place.size.height)).frame(width: place.size.width, height: place.size.height)
                }
            } else {
                square(side)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }

    private func square(_ side: CGFloat) -> some View {
        ZStack {
            if let image {
                if let paper { RoundedRectangle(cornerRadius: side * OuroPictureMetrics.paperCorner, style: .continuous).fill(paper) }
                Image(decorative: image.image, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                // Its square already grows with the text, so the emoji only follows that.
                Text(emoji).font(.system(size: side * OuroPictureMetrics.emoji)).lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: side * OuroPictureMetrics.emojiPlace, height: side * OuroPictureMetrics.emojiPlace)
            }
        }
        .frame(width: side, height: side)
        .accessibilityIgnoresInvertColors()
    }
}
