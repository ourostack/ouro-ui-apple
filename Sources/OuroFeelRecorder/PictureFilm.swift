#if canImport(UIKit) && !os(watchOS)
import Accelerate
import OuroFeelCore
import QuartzCore
import UIKit

/// Films small pictures of what the app draws, as many a second as it can, and turns what can be turned while it does
/// (``FeelRecording/Request/pictures``, ``FeelRecording/Request/turns``).
@MainActor
final class PictureFilm {
    /// How long each turn is watched before the next, in seconds.
    static let turnEvery = 1.4
    /// How many things are turned: more than this and the film would never end.
    static let mostTurned = 6

    private(set) var film: FeelPictures
    /// Something that can be turned: SwiftUI can make its element anew, and then it's found by its name again.
    struct Turnable {
        var name: String
        weak var element: NSObject?
        /// Its value before it was turned one on, so one that was at its end is put back there. Nil when it has none, and then nobody can tell.
        var was: String?
        /// It had gone by the time it was due.
        var isGone = false
    }
    /// One on, then one back. One that was at its end only went back, so that goes on again.
    private enum Step { case on, back, onAgain }
    /// What's left to turn.
    private var turns: [(which: Int, step: Step)] = []
    private var turnables: [Turnable]
    private var nextTurn = 0.6
    private var hasLooked = false
    /// The pictures so far, four bytes a pixel.
    private var shots: [(t: Double, pixels: [UInt8])] = []
    private let picture: UIGraphicsImageRenderer
    /// For a window over another: `drawHierarchy` puts a clear one's emptiness over what's there, so it's drawn apart and laid on top.
    /// UIKit's own, which holds the keyboard, stays over the whole app once that's gone, and every picture came out black.
    private let clear: UIGraphicsImageRenderer
    private let size: CGSize

    init(screen: CGSize, turning turnables: [Turnable], _ things: [FeelPictures.Thing]) {
        // Four points a pixel, and no more than 240 across, so a frame takes little longer on an iPad.
        let width = min(240, max(1, Int(screen.width / 4))), height = max(1, Int((Double(width) * screen.height / max(1, screen.width)).rounded()))
        size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (1, true, .standard)
        picture = UIGraphicsImageRenderer(size: size, format: format)
        let see = UIGraphicsImageRendererFormat()
        (see.scale, see.opaque, see.preferredRange) = (1, false, .standard)
        clear = UIGraphicsImageRenderer(size: size, format: see)
        film = FeelPictures(width: width, height: height, screen: screen)
        film.moments = [.init(t: 0, things: things)]
        film.isStill = UIAccessibility.isReduceMotionEnabled
        film.isWithoutAnimations = !UIView.areAnimationsEnabled
        self.turnables = Array(turnables.prefix(Self.mostTurned))
        film.turned = self.turnables.map(\.name)
        film.notTurned = turnables.count - film.turned.count
        turns = film.turned.indices.flatMap { [($0, .on), ($0, .back)] }
    }

    /// Whether there's nothing left to turn, and the last turn has been watched.
    func isDone(at t: Double) -> Bool { turns.isEmpty && t >= nextTurn }

    /// Whether to look at what's on screen now. Well before a turn, because looking takes a while and nothing is filmed meanwhile.
    func isTimeToLook(at t: Double) -> Bool {
        guard !turns.isEmpty, !hasLooked, t >= nextTurn - 0.3 else { return false }
        hasLooked = true
        return true
    }

    func looked(_ things: [FeelPictures.Thing], at t: Double) { film.moments.append(.init(t: t, things: things)) }

    /// Turns the next thing, when it's time.
    func turn(at t: Double, find: (String) -> NSObject?) {
        guard t >= nextTurn, !turns.isEmpty else { return }
        (nextTurn, hasLooked) = (t + Self.turnEvery, false)
        let (which, step) = turns.removeFirst()
        guard !turnables[which].isGone else { return }
        guard let element = turnables[which].element ?? find(turnables[which].name) else {
            turnables[which].isGone = step == .on
            return
        }
        let now = element.accessibilityValue
        switch step {
        case .on:
            turnables[which].was = now
            element.accessibilityIncrement()
        case .back:
            // It was at its end, so nothing has shown another picture yet: this step back is the one to watch.
            if now != nil, now == turnables[which].was { turns.insert((which, .onAgain), at: 0) }
            element.accessibilityDecrement()
        case .onAgain:
            if now != turnables[which].was { element.accessibilityIncrement() }
        }
    }

    /// Puts back what is still a step off when the film has to end.
    func putBack(find: (String) -> NSObject?) {
        guard let (which, step) = turns.first, step != .on, !turnables[which].isGone,
              let element = turnables[which].element ?? find(turnables[which].name),
              turnables[which].was == nil || turnables[which].was != element.accessibilityValue else { return }
        if step == .back { element.accessibilityDecrement() } else { element.accessibilityIncrement() }
    }

    /// Takes a picture of these windows, from the back to the front.
    func shoot(_ windows: [UIWindow], at t: Double) {
        let image = picture.image { _ in
            for (n, window) in windows.enumerated() {
                let place = window.convert(window.bounds, to: window.screen.coordinateSpace)
                let across = size.width / film.screen.width, down = size.height / film.screen.height
                // What is on screen now, halfway through whatever is moving.
                let on = CGRect(x: place.minX * across, y: place.minY * down, width: place.width * across, height: place.height * down)
                func draw() { window.drawHierarchy(in: on, afterScreenUpdates: false) }
                if n == 0 { draw() } else { clear.image { _ in draw() }.draw(at: .zero) }
            }
        }
        guard let image = image.cgImage else { return }
        let width = film.width, height = film.height
        var four = [UInt8](repeating: 0, count: width * height * 4)
        four.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // The fourth byte goes once the film is over, so the next picture comes sooner.
        shots.append((t, four))
    }

    /// The film, with what was on screen at its end.
    func finished(_ things: [FeelPictures.Thing], at t: Double, ended: String?) -> FeelPictures {
        film.ended = ended
        film.pictures = shots.map { t, four in
            var four = four, three = [UInt8](repeating: 0, count: four.count / 4 * 3)
            let (width, height) = (vImagePixelCount(film.width), vImagePixelCount(film.height))
            four.withUnsafeMutableBytes { four in
                three.withUnsafeMutableBytes { three in
                    var from = vImage_Buffer(data: four.baseAddress, height: height, width: width, rowBytes: film.width * 4)
                    var to = vImage_Buffer(data: three.baseAddress, height: height, width: width, rowBytes: film.width * 3)
                    _ = vImageConvert_RGBA8888toRGB888(&from, &to, vImage_Flags(kvImageNoFlags))
                }
            }
            return .init(t: t, pixels: Data(three))
        }
        let missed = Set(turns.map(\.which)).union(turnables.indices.filter { turnables[$0].isGone })
        film.turned = turnables.indices.filter { !missed.contains($0) }.map { turnables[$0].name }
        film.notTurned += missed.count
        looked(things, at: t)
        return film
    }
}
#endif
