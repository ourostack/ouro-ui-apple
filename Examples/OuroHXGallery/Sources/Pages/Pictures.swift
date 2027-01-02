import ImageIO
import OuroA2UI
import OuroHX
import SwiftUI
import UniformTypeIdentifiers

final class PicturesGalleryPage: GalleryComponentPage {
    override class var page: String { "pictures" }
    override class var title: String { "Pictures" }
    override class var aliases: [String] { ["picture"] }
    @MainActor override class var content: AnyView { AnyView(PicturesPage()) }
}

/// Small pictures as an app uses them: beside words, and in a row at each size. Each has its emoji, then a picture that fills
/// its square, then a drawing in dark ink on its paper. The last row is a screen's own, whose file is saved after it is drawn.
struct PicturesPage: View {
    static let paper = Color(.sRGB, red: 0xF4 / 255, green: 0xE6 / 255, blue: 0xD0 / 255)
    static let sunset = Self.file { canvas in
        canvas.setFillColor(CGColor(srgbRed: 0.98, green: 0.62, blue: 0.36, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
        canvas.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0.55, alpha: 1))
        canvas.fillEllipse(in: CGRect(x: 70, y: 60, width: 100, height: 100))
        canvas.setFillColor(CGColor(srgbRed: 0.2, green: 0.3, blue: 0.5, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 240, height: 100))
    }
    /// A face in dark ink, with nothing behind it.
    static let face = Self.file { canvas in
        canvas.setStrokeColor(CGColor(srgbRed: 0.12, green: 0.1, blue: 0.16, alpha: 1))
        canvas.setLineWidth(14)
        canvas.setLineCap(.round)
        canvas.strokeEllipse(in: CGRect(x: 30, y: 30, width: 180, height: 180))
        canvas.addArc(center: CGPoint(x: 120, y: 120), radius: 48, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
        canvas.strokePath()
        for x in [90, 150] { canvas.strokeLineSegments(between: [CGPoint(x: x, y: 145), CGPoint(x: x, y: 150)]) }
    }

    @State private var problems: [String] = []
    @State private var files = PictureFiles()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                OuroPicture("A drawing from Sam", image: nil, emoji: "🎨")
                OuroPicture("A sunset", image: Self.sunset.flatMap(OuroPictureImage.init), emoji: "🌅")
                OuroPicture("A face", image: Self.face.flatMap(OuroPictureImage.init), emoji: "🙂", paper: Self.paper)
                Text("Three from today")
            }
            OuroItemGroup("In a row") {
                OuroItem("Waiting for it", mediaSize: .md) { OuroPicture("A drawing from Kim", image: nil, emoji: "🎨") } actions: { EmptyView() }
                OuroItem("A small one", mediaSize: .sm) { OuroPicture("A small sunset", image: Self.sunset.flatMap(OuroPictureImage.init), emoji: "🌅") } actions: { EmptyView() }
                OuroItem("On paper", mediaSize: .md) { OuroPicture("A face on paper", image: Self.face.flatMap(OuroPictureImage.init), emoji: "🙂", paper: Self.paper) } actions: { EmptyView() }
                OuroItem("A large one", mediaSize: .lg) { OuroPicture("A large sunset", image: Self.sunset.flatMap(OuroPictureImage.init), emoji: "🌅") } actions: { EmptyView() }
            }
            OuroScreen(tree) { _ in tree } onProblems: { problems = $0.map(\.message) }
                .ouroScreenPictures(files.pictures)
            OuroButton("Save the drawing", variant: .outline) { files.save(Self.face, as: "pictures/maya.png") }
            ForEach(problems, id: \.self) { Text($0) }
        }
    }

    private var tree: ComposedNode {
        ComposedNode(id: "row", component: "Screen.Item", props: ["title": .string("Maya"), "description": .string("From the app's own files"), "variant": .string("outline"),
                                                                  "mediaSize": .string("md"), "media": .string("picture")], children: [
            ComposedNode(id: "picture", component: "Screen.Picture", props: ["label": .string("A drawing from Maya"), "file": .string("pictures/maya.png"), "emoji": .string("🖍️"),
                                                                             "paper": .string("#f4e6d0")]),
        ])
    }

    private static func file(_ draw: (CGContext) -> Void) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: 240, height: 240, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(canvas)
        let data = NSMutableData()
        guard let image = canvas.makeImage(), let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}

/// The page's stand-in for an app's files.
@MainActor private final class PictureFiles {
    private var files: [String: Data] = [:]
    private(set) lazy var pictures = OuroScreenPictures { [weak self] path in await self?.files[path] }

    func save(_ data: Data?, as path: String) {
        files[path] = data
        pictures.fileWritten(path)
    }
}
