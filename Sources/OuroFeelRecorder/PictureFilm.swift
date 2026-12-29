#if canImport(UIKit) && !os(watchOS)
import OuroFeelCore
import QuartzCore
import UIKit

/// Films small pictures of what the app draws, as many a second as it can, and turns what can be turned while it does
/// (``FeelRecording/Request/pictures``, ``FeelRecording/Request/turns``).
@MainActor
final class PictureFilm {
    /// How long each turn is watched before the next, in seconds.
    static let turnEvery = 1.3
    /// How many things are turned: more than this and the film would never end.
    static let mostTurned = 6

    private(set) var film: FeelPictures
    /// What's left to turn: which, by its name, and whether it's a step on.
    private var turns: [(name: String, isOn: Bool)] = []
    private var nextTurn = 0.4
    private let picture: UIGraphicsImageRenderer
    private let size: CGSize

    init(screen: CGSize, turning names: [String], before: [FeelPictures.Thing]) {
        // Four points a pixel, and no more than 120 across, so a frame takes no longer on an iPad.
        let width = min(120, max(1, Int(screen.width / 4))), height = max(1, Int((Double(width) * screen.height / max(1, screen.width)).rounded()))
        size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
        picture = UIGraphicsImageRenderer(size: size, format: format)
        film = FeelPictures(width: width, height: height, screen: screen)
        film.before = before
        film.isStill = UIAccessibility.isReduceMotionEnabled
        film.isWithoutAnimations = !UIView.areAnimationsEnabled
        film.turned = Array(names.prefix(Self.mostTurned))
        film.isCut = names.count > Self.mostTurned
        turns = film.turned.flatMap { [($0, true), ($0, false)] }
    }

    /// Whether there's nothing left to turn, and the last turn has been watched.
    func isDone(at t: Double) -> Bool { turns.isEmpty && t >= nextTurn }

    /// The next thing to turn, when it's time.
    func due(at t: Double) -> (name: String, isOn: Bool)? {
        guard t >= nextTurn, !turns.isEmpty else { return nil }
        nextTurn = t + Self.turnEvery
        return turns.removeFirst()
    }

    /// Takes a picture of these windows, from the back to the front.
    func shoot(_ windows: [UIWindow], at t: Double) {
        let image = picture.image { _ in
            for window in windows {
                let place = window.convert(window.bounds, to: window.screen.coordinateSpace)
                let across = size.width / film.screen.width, down = size.height / film.screen.height
                // What is on screen now, halfway through whatever is moving.
                window.drawHierarchy(in: CGRect(x: place.minX * across, y: place.minY * down, width: place.width * across, height: place.height * down), afterScreenUpdates: false)
            }
        }
        guard let image = image.cgImage else { return }
        let width = film.width, height = film.height
        var four = [UInt8](repeating: 0, count: width * height * 4)
        four.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var three = Data(count: width * height * 3)
        three.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            for p in 0..<(width * height) { for c in 0..<3 { out[p * 3 + c] = four[p * 4 + c] } }
        }
        film.pictures.append(.init(t: t, pixels: three))
    }

    /// The film, with what was on screen at its end.
    func finished(_ after: [FeelPictures.Thing], isCut: Bool) -> FeelPictures {
        film.after = after
        film.isCut = film.isCut || isCut
        return film
    }
}
#endif
