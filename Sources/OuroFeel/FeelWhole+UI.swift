#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import OuroFeelCore
#if canImport(UIKit)
import UIKit
#endif
import Vision
public import XCTest

extension OuroFeel {
    /// Words are whole (the content is the canvas): in each pose, no text on screen is cut short with an ellipsis its
    /// own words don't have. The words come from accessibility, which always has them in full; the picture of the
    /// screen is read with Vision, and a line inside a label's frame that ends in "…" was cut.
    ///
    /// Name in `ignoring`, by identifier or label, text that is meant to be a preview (a message's first line).
    /// Text in a row that scrolls sideways is judged too: scrolling the row doesn't bring back a cut word.
    ///
    /// Over a panel that is meant to cover the page, use ``wordsAreWhole(on:ignoring:poses:)``.
    public func wordsAreWhole(ignoring: [String] = [], poses: [FeelPose] = [.current]) -> FeelResult {
        wordsAreWhole(onPanel: nil, ignoring: ignoring, poses: poses)
    }

    /// ``wordsAreWhole(ignoring:poses:)`` for a panel that covers the page, named by identifier as in
    /// ``clearOfChrome(on:ignoring:poses:)``: only its words are judged.
    public func wordsAreWhole(on panel: String, ignoring: [String] = [], poses: [FeelPose] = [.current]) -> FeelResult {
        wordsAreWhole(onPanel: panel, ignoring: ignoring, poses: poses)
    }

    private func wordsAreWhole(onPanel panel: String?, ignoring: [String], poses: [FeelPose]) -> FeelResult {
        var results: [FeelResult] = []
        for pose in poses {
            pose.apply(self)
            let read = words(on: panel, ignoring: Set(ignoring))
            var result = FeelWhole.check(read.words, labels: read.labels, lines: readLines(window: read.window),
                                         window: read.window, pose: pose.name)
            if let panel, !read.found { result.findings.append(.couldNotCheck("\"\(panel)\" was not on screen in \(pose.name)")) }
            results.append(result)
        }
        #if os(iOS)
        if poses.contains(where: { $0.orientation != nil }) { FeelPose.portrait.apply(self) }
        #endif
        var result = FeelWhole.combine(results)
        result.environment = environment
        return result
    }

    /// The app's window as it is drawn now, top up. A phone on its side hands over its pixels still in portrait, with a
    /// note of which way is up that `cgImage` drops: unturned, no word on a wide phone could be read and every crop
    /// missed. Give the app's `frame` when it's known, and an app that fills the screen isn't asked for anything.
    /// `inner` takes an open Duo's, for a check that takes many.
    func picture(frame known: CGRect? = nil, inner: (() -> CGImage?)? = nil) -> CGImage? {
        #if os(macOS)
        app.windows.firstMatch.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        // On its side, XCTest's picture of the app has lost most of the screen (Drift Remote on an iPhone 17: 3 lines of
        // Help read out of 14), while its picture of the whole screen has all of it. So an app that fills the screen is
        // read from that one.
        guard let frame = known ?? appFrame(), !frame.isEmpty else { return nil }
        let screen = XCUIScreen.main.screenshot().image
        if frame.origin == .zero, abs(screen.size.width - frame.width) < 2, abs(screen.size.height - frame.height) < 2 {
            return Self.upright(screen)
        }
        do {
            guard try openDuo() else { return Self.upright(app.screenshot().image) }
            if let inner { return inner() }
            return Self.upright(camera(open: true)())
        } catch {
            // Guessing would hand the check a black picture of an open Duo.
            Self.screenRead.losePicture("\(error)")
            return nil
        }
        #endif
    }

    #if !os(macOS)
    /// Where the app is on screen, asked twice; nil when it still can't be read, which the check then reports. A read that
    /// hangs on a busy Mac comes back empty, and `app.screenshot()` would then fail the test as if the app had no window (#676).
    func appFrame() -> CGRect? {
        let start = Date(), frame = app.frame
        guard frame.isEmpty else { return frame }
        let seconds = Date().timeIntervalSince(start), unread = Self.screenRead.unread
        if let read = readScreen()?.frame, !read.isEmpty {
            Self.screenRead.foundFrame(unread: unread)
            return read
        }
        Self.screenRead.loseFrame(after: seconds, unread: unread)
        return nil
    }

    /// Whether this is an iPhone Duo held open. It has two screens and the main one is always the front: open, that one's
    /// picture and the app's own are black, while the window's is what the inner screen shows (Anyhoo run 52087084904).
    var isOpenDuo: Bool { (try? openDuo()) ?? false }

    /// The same, throwing when the app's window can't be read.
    func openDuo() throws -> Bool {
        // An iPad with another display has two screens too, and no phone's front is 600 points across. A snapshot throws
        // when the app has no window, where `frame` would fail the test.
        let front = Self.front
        guard XCUIScreen.screens.count > 1, min(front.width, front.height) < 600 else { return false }
        let window = app.windows.firstMatch, start = Date()
        var inner = try window.snapshot().frame.size
        let seconds = Date().timeIntervalSince(start)
        // No size at all isn't the inner screen's, and a picture of that window would fail the test (#676).
        if inner.width * inner.height == 0 { inner = try window.snapshot().frame.size }
        guard inner.width * inner.height > 0 else { throw EmptyWindow(description: FeelScreenRead.cameBackEmpty(after: seconds)) }
        return abs(min(inner.width, inner.height) - min(front.width, front.height)) >= 2 || abs(max(inner.width, inner.height) - max(front.width, front.height)) >= 2
    }

    struct EmptyWindow: Error, CustomStringConvertible { let description: String }

    /// The main screen's size, which no fold changes.
    @MainActor static let front = XCUIScreen.main.screenshot().image.size

    /// Takes the picture of the screen in use, over and over. An open Duo held tall can hand it over upside down with a
    /// note that it isn't, so its words say which way is up, and a page with none stays as it came. Reading
    /// them is slow: one camera reads them until it has an answer, or `readings` times, and keeps it. Make a new one after the
    /// phone is turned.
    ///
    /// Its first picture of an open Duo is of the app's window. When the inner screen's own is the same size, the rest are of
    /// that screen and ask the app nothing (#799); an app that shares the screen stays with its window.
    func camera(open: Bool? = nil, readings: Int = .max) -> () -> UIImage {
        var upsideDown: Bool?, left = readings, first = true, screen: XCUIScreen?
        return { [self] in
            guard open ?? isOpenDuo else { return XCUIScreen.main.screenshot().image }
            let inner = screen?.screenshot().image ?? app.windows.firstMatch.screenshot().image
            if first {
                first = false
                screen = XCUIScreen.screens.first { $0.screenshot().image.size == inner.size }
            }
            guard inner.imageOrientation == .up, let picture = inner.cgImage else { return inner }
            if upsideDown == nil, left > 0 {
                upsideDown = Self.isUpsideDown(picture)
                left -= 1
            }
            return upsideDown == true ? UIImage(cgImage: picture, scale: inner.scale, orientation: .down) : inner
        }
    }

    /// Whether most lines of words in `picture` stand on their heads; nil when it has no words. Vision reads such a line as
    /// well as any other, and its corners say which way up it is; only its accurate reading gives them.
    static func isUpsideDown(_ picture: CGImage) -> Bool? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil, let lines = request.results, !lines.isEmpty else { return nil }
        return lines.count { $0.topLeft.y < $0.bottomLeft.y } * 2 > lines.count
    }

    static func upright(_ image: UIImage) -> CGImage? {
        guard image.imageOrientation != .up else { return image.cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }.cgImage
    }
    #endif

    /// The lines of words in a picture of the app, each with its frame in the app's points; none when it can't be read,
    /// which the check reports as "could not check".
    func readLines(window: CGRect) -> [FeelReadLine] {
        guard let picture = picture(), window.width > 0, window.height > 0 else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Correction rewrites a cut word into a whole one, which is the very thing looked for.
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { seen in
            guard let text = seen.topCandidates(1).first?.string else { return nil }
            let box = seen.boundingBox
            return FeelReadLine(text: text, frame: CGRect(x: window.minX + box.minX * window.width,
                                                         y: window.minY + (1 - box.maxY) * window.height,
                                                         width: box.width * window.width, height: box.height * window.height))
        }
    }
}
#endif
