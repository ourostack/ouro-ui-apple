public import Foundation
import ImageIO
import zlib

/// A picture that was checked before it was decoded, for ``OuroPicture``: a PNG, a JPEG or a WebP that is whole and no more
/// than 1024 pixels on a side.
///
/// The bytes may have come from a stranger, so their kind and their size are read first, and nothing goes by a file's name.
/// Anything else gives nil. It decodes the picture, so make one away from the main thread.
public struct OuroPictureImage: @unchecked Sendable {
    /// The most pixels a side may have.
    public static let maximumPixels = 1024
    /// The most pixels a side keeps: the largest place a picture is drawn in, 112 points, at three pixels to a point, with room
    /// to spare.
    static let keptPixels = 384

    /// Turned the way its EXIF orientation says, and its first frame when it moves. It never changes, so threads can share it.
    package let image: CGImage

    /// Bytes after the picture's end are ignored.
    public init?(_ data: Data) {
        guard let found = OuroPictureBytes.check(data), found.width <= Self.maximumPixels, found.height <= Self.maximumPixels,
              let source = CGImageSourceCreateWithData(data.prefix(found.end) as CFData, nil), CGImageSourceGetType(source) as String? == found.kind else { return nil }
        // A picture much longer than it is wide keeps its pixels, or its short side would round to nothing.
        let isThin = max(found.width, found.height) > min(found.width, found.height) * Self.keptPixels
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: isThin ? Self.maximumPixels : Self.keptPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        self.image = image
    }

    /// The memory it holds.
    package var byteCount: Int { image.bytesPerRow * image.height }
}

/// What a picture's own bytes say, read without decoding it.
struct OuroPictureBytes: Equatable {
    let kind: String
    let width: Int
    let height: Int
    /// Where the picture ends. There can be bytes after it.
    let end: Int

    /// Nil when it isn't a PNG, a JPEG or a WebP, or stops before its end.
    static func check(_ data: Data) -> OuroPictureBytes? {
        data.withUnsafeBytes { raw in
            let bytes = Reader(bytes: raw)
            return png(bytes) ?? jpeg(bytes) ?? webP(bytes)
        }
    }

    private struct Reader {
        let bytes: UnsafeRawBufferPointer

        var count: Int { bytes.count }
        subscript(_ at: Int) -> Int? { bytes.indices.contains(at) ? Int(bytes[at]) : nil }

        /// A number of `length` bytes, its largest first.
        func big(_ at: Int, _ length: Int) -> Int? {
            guard at >= 0, at + length <= count else { return nil }
            return (at..<at + length).reduce(0) { $0 << 8 | Int(bytes[$1]) }
        }

        func little(_ at: Int, _ length: Int) -> Int? {
            guard at >= 0, at + length <= count else { return nil }
            return (at..<at + length).reversed().reduce(0) { $0 << 8 | Int(bytes[$1]) }
        }

        /// PNG's own, of bytes that are there.
        func checksum(_ at: Int, _ length: Int) -> Int {
            Int(crc32(0, bytes.baseAddress?.advanced(by: at).assumingMemoryBound(to: UInt8.self), UInt32(length)))
        }

        func holds(_ text: String, at: Int) -> Bool {
            at >= 0 && at + text.utf8.count <= count && bytes[at..<at + text.utf8.count].elementsEqual(text.utf8)
        }
    }

    /// Each side is at least one pixel.
    private init?(_ kind: String, _ size: (width: Int, height: Int)?, end: Int) {
        guard let size, size.width > 0, size.height > 0 else { return nil }
        self.kind = kind
        width = size.width
        height = size.height
        self.end = end
    }

    private static func larger(_ a: (width: Int, height: Int)?, _ b: (width: Int, height: Int)) -> (width: Int, height: Int) {
        (max(a?.width ?? 0, b.width), max(a?.height ?? 0, b.height))
    }

    /// Chunk by chunk, to IEND.
    private static func png(_ bytes: Reader) -> OuroPictureBytes? {
        guard bytes.big(0, 4) == 0x8950_4E47, bytes.big(4, 4) == 0x0D0A_1A0A, bytes.big(8, 4) == 13, bytes.holds("IHDR", at: 12),
              let width = bytes.big(16, 4), let height = bytes.big(20, 4) else { return nil }
        var at = 8, hasPixels = false
        while let length = bytes.big(at, 4) {
            let end = at + 12 + length
            guard end <= bytes.count else { return nil }
            // ImageIO draws a damaged picture as far as it can, so its own checksums tell. Chunks that matter start with a capital.
            if let first = bytes[at + 4], first & 0x20 == 0, bytes.checksum(at + 4, length + 4) != bytes.big(end - 4, 4) { return nil }
            if bytes.holds("IDAT", at: at + 4) { hasPixels = true }
            if bytes.holds("IEND", at: at + 4) { return hasPixels ? OuroPictureBytes("public.png", (width, height), end: end) : nil }
            at = end
        }
        return nil
    }

    /// Segment by segment, to the end marker after its image data. A thumbnail is inside a segment, so its own end marker is
    /// stepped over.
    private static func jpeg(_ bytes: Reader) -> OuroPictureBytes? {
        guard bytes.big(0, 2) == 0xFFD8 else { return nil }
        var at = 2, size: (width: Int, height: Int)?, hasPixels = false
        while bytes[at] == 0xFF {
            // Any number of FF may come before a marker.
            while bytes[at + 1] == 0xFF { at += 1 }
            guard let marker = bytes[at + 1] else { return nil }
            at += 2
            switch marker {
            case 0xD9: return hasPixels ? OuroPictureBytes("public.jpeg", size, end: at) : nil
            case 0x01, 0xD0...0xD7: continue
            case 0x00, 0xD8: return nil
            default: break
            }
            guard let length = bytes.big(at, 2), length >= 2, at + length <= bytes.count else { return nil }
            // A frame's header, in each of JPEG's ways to write one. C4, C8 and CC are something else.
            if 0xC0...0xCF ~= marker, ![0xC4, 0xC8, 0xCC].contains(marker) {
                guard length >= 8, let height = bytes.big(at + 3, 2), let width = bytes.big(at + 5, 2), width > 0, height > 0 else { return nil }
                size = larger(size, (width, height))
            }
            at += length
            if marker == 0xDA {
                hasPixels = true
                // In image data, FF is followed by 00, by a restart marker or by the next segment's marker.
                while let byte = bytes[at], let next = bytes[at + 1], byte != 0xFF || next == 0 || 0xD0...0xD7 ~= next { at += byte == 0xFF ? 2 : 1 }
            }
        }
        return nil
    }

    /// As long as its header says. The canvas and every frame count toward its size.
    private static func webP(_ bytes: Reader) -> OuroPictureBytes? {
        guard bytes.holds("RIFF", at: 0), bytes.holds("WEBP", at: 8), let length = bytes.little(4, 4), length + 8 <= bytes.count else { return nil }
        let end = length + 8
        var at = 12, size: (width: Int, height: Int)?, hasPixels = false
        while at + 8 <= end, let length = bytes.little(at + 4, 4) {
            let start = at + 8
            guard start + length <= end else { return nil }
            if bytes.holds("VP8X", at: at) {
                guard length >= 10, let width = bytes.little(start + 4, 3), let height = bytes.little(start + 7, 3) else { return nil }
                size = larger(size, (width + 1, height + 1))
            } else if bytes.holds("ANMF", at: at) {
                guard length >= 24, let width = bytes.little(start + 6, 3), let height = bytes.little(start + 9, 3) else { return nil }
                size = larger(size, (width + 1, height + 1))
                // Its own chunks come after its 16 bytes.
                at = start + 16
                continue
            } else if bytes.holds("VP8 ", at: at) {
                guard length >= 10, bytes.big(start + 3, 3) == 0x9D012A, let width = bytes.little(start + 6, 2), let height = bytes.little(start + 8, 2) else { return nil }
                size = larger(size, (width & 0x3FFF, height & 0x3FFF))
                hasPixels = true
            } else if bytes.holds("VP8L", at: at) {
                guard length >= 5, bytes[start] == 0x2F, let bits = bytes.little(start + 1, 4) else { return nil }
                size = larger(size, (bits & 0x3FFF + 1, bits >> 14 & 0x3FFF + 1))
                hasPixels = true
            }
            at = start + length + length % 2
        }
        return hasPixels ? OuroPictureBytes("org.webmproject.webp", size, end: end) : nil
    }
}
