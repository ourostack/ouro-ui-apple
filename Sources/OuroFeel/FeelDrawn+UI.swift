#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// What you send shows (the content is the canvas): `words`, just sent or saved, are drawn on screen within
    /// `within` seconds, top to bottom. Send a message longer than a few lines: a short one can draw where a long one
    /// leaves its room blank. Accessibility says where they are, and the picture says whether anything is drawn there.
    public func sentWordsShow(_ words: String..., within: TimeInterval = 1) -> FeelResult {
        let end = Date().addingTimeInterval(within)
        var result: FeelResult
        repeat {
            result = FeelDrawn.check(drawn(words), within: within)
        } while !result.passed && Date() < end
        result.environment = environment
        return result
    }

    func drawn(_ words: [String]) -> [FeelDrawnWords] {
        guard let root = try? app.snapshot() else { return words.map { FeelDrawnWords(words: $0, frame: nil) } }
        let window = Self.mainWindow(root), picture = picture()
        return words.map { words in
            let found = Self.place(of: words, in: root, within: window)
            guard !found.isNull else { return FeelDrawnWords(words: words, frame: nil) }
            return FeelDrawnWords(words: words, frame: found, ink: picture.map { Self.ink(in: found, of: $0, window: window) } ?? [])
        }
    }

    /// Where the words are on screen: the innermost element that says them, less what a scroll view cuts off. A field
    /// that still holds what was typed is not the message.
    static func place(of words: String, in node: any XCUIElementSnapshot, within: CGRect) -> CGRect {
        let type = node.elementType, frame = node.frame
        if controlTypes.contains(type), type != .cell, type != .button { return .null }
        let inner = scrollTypes.contains(type) ? within.intersection(frame) : within
        for child in node.children {
            let found = place(of: words, in: child, within: inner)
            if !found.isNull { return found }
        }
        let shown = frame.intersection(within)
        return said(node).contains(words) && !shown.isEmpty ? shown : .null
    }

    /// For each point down `frame`, whether letters or a picture cross it: more edges than the two of a plain fill or a
    /// separator.
    static func ink(in frame: CGRect, of picture: CGImage, window: CGRect) -> [Bool] {
        let width = Int(frame.width), height = Int(frame.height), gray = gray(in: frame, of: picture, window: window)
        guard !gray.isEmpty else { return [] }
        return (0..<height).map { y in
            (1..<width).count { x in abs(Int(gray[y * width + x]) - Int(gray[y * width + x - 1])) >= 12 } > 4
        }
    }

    /// `frame` of the picture in gray, one value a point, row by row; empty when it can't be read.
    static func gray(in frame: CGRect, of picture: CGImage, window: CGRect) -> [UInt8] {
        let scale = CGFloat(picture.width) / window.width, width = Int(frame.width), height = Int(frame.height)
        let area = CGRect(x: (frame.minX - window.minX) * scale, y: (frame.minY - window.minY) * scale,
                          width: frame.width * scale, height: frame.height * scale)
        guard width > 1, height > 0, let crop = picture.cropping(to: area) else { return [] }
        var gray = [UInt8](repeating: 0, count: width * height)
        let read = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return read ? gray : []
    }
}
#endif
