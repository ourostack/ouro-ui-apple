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
    func picture(frame known: CGRect? = nil) -> CGImage? {
        #if os(macOS)
        app.windows.firstMatch.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        // On its side, XCTest's picture of the app has lost most of the screen (Drift Remote on an iPhone 17: 3 lines of
        // Help read out of 14), while its picture of the whole screen has all of it. So an app that fills the screen is
        // read from that one.
        let screen = XCUIScreen.main.screenshot().image, frame = known ?? app.frame
        if frame.origin == .zero, abs(screen.size.width - frame.width) < 2, abs(screen.size.height - frame.height) < 2 {
            return Self.upright(screen)
        }
        // An iPhone Duo has two screens and the main one is always the front. Open, the app's own picture is black, while
        // its window's is what the inner screen shows (Anyhoo run 52087084904).
        guard XCUIScreen.screens.count > 1 else { return Self.upright(app.screenshot().image) }
        let inner = app.windows.firstMatch.screenshot().image
        guard let picture = Self.upright(inner) else { return nil }
        // Held tall, it comes upside down with a note that it isn't.
        return inner.imageOrientation == .up && Self.isUpsideDown(picture) ? Self.upright(UIImage(cgImage: picture, scale: 1, orientation: .down)) : picture
        #endif
    }

    /// Whether most lines of words in `picture` stand on their heads. Vision reads such a line as well as any other, and
    /// its corners say which way up it is; only its accurate reading gives them. A picture with no words is taken as it is.
    static func isUpsideDown(_ picture: CGImage) -> Bool {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil, let lines = request.results else { return false }
        return lines.count { $0.topLeft.y < $0.bottomLeft.y } * 2 > lines.count
    }

    #if !os(macOS)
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
