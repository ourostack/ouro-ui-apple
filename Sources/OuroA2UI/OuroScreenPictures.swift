public import Foundation
import Observation
import OuroHX
public import SwiftUI

/// Preview: the app's own files that a screen's `Screen.Picture`s are drawn from. An `OuroApp` has one already. Give an
/// ``OuroScreen`` one with ``SwiftUICore/View/ouroScreenPictures(_:)``, and say when a file has changed.
///
/// ```swift
/// let pictures = OuroScreenPictures { path in await files.data(path) }
///
/// OuroScreen(tree) { … }.ouroScreenPictures(pictures)
///
/// await files.save(drawing, as: "pictures/7f3a.png")
/// pictures.fileWritten("pictures/7f3a.png")
/// ```
///
/// It reads a file when a picture of it is first drawn, and again each time the file is written until there is a picture to show.
/// That one then stays, whatever is written later, so a new picture needs a new path. What isn't a whole PNG, JPEG or WebP of
/// at most 1024 pixels a side leaves the emoji there.
@MainActor public final class OuroScreenPictures {
    /// One file, as far as a picture of it goes. Each picture on the screen holds its own.
    @Observable final class Place {
        let path: String
        fileprivate(set) var image: OuroPictureImage?
        /// Counts the times it was deleted: what was read before then isn't there any more.
        @ObservationIgnored fileprivate var deletions = 0
        @ObservationIgnored fileprivate var isReading = false
        @ObservationIgnored fileprivate var wasWritten = false

        fileprivate init(path: String) { self.path = path }
    }

    private struct Known { weak var place: Place? }

    private let read: @Sendable (String) async -> Data?
    private let room: Int
    private var known: [String: Known] = [:]
    /// Pictures that stay though none of them may be on the screen, the last one drawn last.
    private var kept: [Place] = []

    /// - Parameter read: Gives a file's bytes, or nil when there is none. It must see every write and delete this was told of.
    public convenience init(read: @escaping @Sendable (_ path: String) async -> Data?) { self.init(room: 64 << 20, read: read) }

    /// - Parameter room: The bytes of memory for pictures that aren't on the screen.
    init(room: Int, read: @escaping @Sendable (String) async -> Data?) {
        self.room = room
        self.read = read
    }

    /// A file was saved at this path.
    public func fileWritten(_ path: String) {
        guard let place = known[Self.name(path)]?.place, place.image == nil else { return }
        place.wasWritten = true
        look(at: place)
    }

    /// The file at this path was deleted. The emoji shows until another is written.
    public func fileDeleted(_ path: String) {
        guard let place = known[Self.name(path)]?.place else { return }
        place.deletions += 1
        place.wasWritten = false
        place.image = nil
        kept.removeAll { $0 === place }
    }

    func place(_ path: String) -> Place {
        let name = Self.name(path)
        if let place = known[name]?.place { return place }
        let place = Place(path: path)
        known[name] = Known(place: place)
        return place
    }

    /// A picture of it is on the screen now.
    func appeared(_ place: Place) { if place.image == nil { look(at: place) } else { keep(place) } }

    private func look(at place: Place) {
        guard !place.isReading else { return }
        place.isReading = true
        place.wasWritten = false
        let deletions = place.deletions
        Task { [read, path = place.path] in
            let image = await Self.picture(path, read)
            place.isReading = false
            if place.deletions == deletions, let image {
                place.image = image
                keep(place)
            } else if place.wasWritten {
                look(at: place)
            }
        }
    }

    /// Away from the main thread, because it decodes.
    @concurrent private nonisolated static func picture(_ path: String, _ read: @Sendable (String) async -> Data?) async -> OuroPictureImage? {
        await read(path).flatMap(OuroPictureImage.init)
    }

    private func keep(_ place: Place) {
        kept.removeAll { $0 === place }
        kept.append(place)
        var size = kept.reduce(0) { $0 + ($1.image?.byteCount ?? 0) }
        while size > room, kept.count > 1 { size -= kept.removeFirst().image?.byteCount ?? 0 }
        known = known.filter { $0.value.place != nil }
    }

    /// A slash more at the start or in the middle names the same file.
    private static func name(_ path: String) -> String {
        path.utf8.split(separator: UInt8(ascii: "/")).map { String(decoding: $0, as: UTF8.self) }.joined(separator: "/")
    }
}

extension EnvironmentValues {
    @Entry package var ouroScreenPictures: OuroScreenPictures?
}

extension View {
    /// Preview: where a screen's `Screen.Picture`s come from. Without this they show their emoji.
    public func ouroScreenPictures(_ pictures: OuroScreenPictures?) -> some View { environment(\.ouroScreenPictures, pictures) }
}

/// `Screen.Picture` as Ouro HX's ``OuroPicture``.
struct OuroScreenPicture: View {
    let node: ComposedNode
    @Environment(\.ouroScreenPictures) private var pictures

    var body: some View {
        if let pictures {
            Drawn(node: node, pictures: pictures, place: pictures.place(node.text("file")))
        } else {
            Self.picture(node, nil)
        }
    }

    /// Holds its place for as long as it is on the screen.
    private struct Drawn: View {
        let node: ComposedNode
        let pictures: OuroScreenPictures
        let place: OuroScreenPictures.Place

        var body: some View {
            OuroScreenPicture.picture(node, place.image)
                .onAppear { pictures.appeared(place) }
                .onChange(of: ObjectIdentifier(place)) { pictures.appeared(place) }
        }
    }

    private static func picture(_ node: ComposedNode, _ image: OuroPictureImage?) -> OuroPicture {
        OuroPicture(node.props["@label"]?.string ?? node.text("label"), image: image, emoji: node.text("emoji"), paper: node.props["paper"]?.string.flatMap(color))
    }

    /// `#` and six hex digits, which the tree's check has made sure of.
    private static func color(_ text: String) -> Color? {
        guard OuroScreenCatalog.isColor(text), let rgb = Int(text.dropFirst(), radix: 16) else { return nil }
        return Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}
