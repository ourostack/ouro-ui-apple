import Foundation
import ImageIO
@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// `OuroPictureImage`: which bytes give a picture.
@Suite struct PictureImageTests {
    /// Its left half is red and its right half blue.
    static func drawn(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    static func file(_ type: UTType, _ width: Int = 32, _ height: Int = 16, orientation: Int = 1) -> Data {
        let data = NSMutableData()
        let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, drawn(width, height), [kCGImagePropertyOrientation: orientation] as CFDictionary)
        CGImageDestinationFinalize(file)
        return data as Data
    }

    /// The colour at a place from 0 to 1 across and down: "red", "blue" or something else.
    static func color(_ image: CGImage, _ x: Double, _ y: Double) -> String {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .none
        let width = Double(image.width), height = Double(image.height)
        context.draw(image, in: CGRect(x: -(width * x).rounded(.down), y: -(height * (1 - y)).rounded(.down), width: width, height: height))
        return switch (pixel[0], pixel[2]) {
        case (200..., ...60): "red"
        case (...60, 200...): "blue"
        default: "\(pixel)"
        }
    }

    /// Made by libwebp: 16 by 8 red pixels, lossless and lossy; two frames, red and then blue; and 1025 by 1.
    static let webPs = [
        "UklGRhwAAABXRUJQVlA4TA8AAAAvD8ABAAcQ/Y/+ByKi/wEA",
        "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoQAAgAAUAmJaACdLoB+AADsAD+8ut//NgVzXPv9//S4P0uD9Lg/9KQAAA=",
        "UklGRoQAAABXRUJQVlA4WAoAAAACAAAADwAABwAAQU5JTQYAAAAAAAAAAABBTk1GKAAAAAAAAAAAAA8AAAcAAGQAAAJWUDhMDwAAAC8PwAEABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAA8AAAcAAGQAAABWUDhMDwAAAC8PwAEABxDR//4HIqL/AQA=",
    ].map { Data(base64Encoded: $0)! }
    static let wideWebP = Data(base64Encoded: "UklGRhwAAABXRUJQVlA4TA8AAAAvAAQAAAcQ/Y/+ByKi/wEA")!

    /// A JPEG whose first segment holds a whole JPEG of its own, as a camera's holds a thumbnail.
    static var withThumbnail: Data {
        let thumbnail = file(.jpeg, 16, 8), whole = file(.jpeg)
        let length = thumbnail.count + 2
        return whole.prefix(2) + [0xFF, 0xEF, UInt8(length >> 8), UInt8(length & 0xFF)] + thumbnail + whole.dropFirst(2)
    }

    @Test(arguments: [file(.png), file(.jpeg), withThumbnail] + webPs) func aWholePictureShowsWhateverFollowsIt(_ data: Data) throws {
        for data in [data, data + Data("anything".utf8), Data([0]) + data] {
            // A slice starts at another index than 0.
            let data = data.first == 0 ? data.dropFirst() : data
            let image = try #require(OuroPictureImage(data)).image
            #expect(image.width == image.height * 2)
            #expect(Self.color(image, 0.1, 0.5) == "red")
        }
    }

    @Test(arguments: [file(.png), file(.jpeg), withThumbnail] + webPs) func oneCutShortAnywhereNever(_ data: Data) {
        for count in 0..<data.count { #expect(OuroPictureImage(data.prefix(count)) == nil, "the first \(count) of \(data.count) bytes") }
    }

    @Test func aDamagedOneNever() throws {
        var png = Self.file(.png)
        let pixels = try #require(png.range(of: Data("IDAT".utf8))).upperBound
        for at in pixels..<pixels + 12 { png[at] ^= 0xFF }
        #expect(OuroPictureImage(png) == nil)
    }

    @Test(arguments: [UTType.png, .jpeg]) func aSideHasAtMost1024Pixels(_ type: UTType) {
        #expect(OuroPictureImage(Self.file(type, 1024, 1024)) != nil)
        #expect(OuroPictureImage(Self.file(type, 1025, 4)) == nil)
        #expect(OuroPictureImage(Self.file(type, 4, 1025)) == nil)
        #expect(OuroPictureImage(Self.wideWebP) == nil)
        // Its short side would round to nothing at the size a picture is kept.
        #expect(OuroPictureImage(Self.file(type, 1024, 2)) != nil)
    }

    @Test(arguments: [UTType.gif, .tiff, .heic, .bmp]) func anotherKindNeverShows(_ type: UTType) {
        #expect(OuroPictureImage(Self.file(type)) == nil)
        #expect(OuroPictureImage(Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8)) == nil)
    }

    /// 6 is a phone held upright: the file's left is the picture's top.
    @Test func itTurnsTheWayItsOrientationSays() throws {
        let image = try #require(OuroPictureImage(Self.file(.jpeg, 64, 32, orientation: 6))).image
        #expect((image.width, image.height) == (32, 64))
        #expect(Self.color(image, 0.5, 0.1) == "red")
        #expect(Self.color(image, 0.5, 0.9) == "blue")
    }

    @Test func aLargeOneIsKeptSmallAndASmallOneAsItIs() throws {
        #expect(try #require(OuroPictureImage(Self.file(.png, 1024, 512))).image.width == OuroPictureImage.keptPixels)
        #expect(try #require(OuroPictureImage(Self.file(.png, 20, 10))).image.width == 20)
    }
}

/// `OuroPicture` as it is drawn.
@Suite @MainActor struct PictureTests {
    /// What is drawn, in points from the top left.
    private func ink(_ view: some View, where isInk: (UInt8, UInt8, UInt8, UInt8) -> Bool = { $3 > 8 }) throws -> CGRect {
        let image = try #require(OuroSnapshot.render(view.ouroTheme(.pearl))), scale = OuroSnapshot.scale
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var box = CGRect.null
        for y in 0..<image.height {
            for x in 0..<image.width {
                let at = (y * image.width + x) * 4
                if isInk(pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]) { box = box.union(CGRect(x: x, y: y, width: 1, height: 1)) }
            }
        }
        return box.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }

    private let wide = OuroPictureImage(PictureImageTests.file(.png, 64, 32))!
    private let paper = Color(.sRGB, red: 0, green: 1, blue: 0)

    private func picture(_ image: OuroPictureImage?, paper: Color? = nil) -> OuroPicture { OuroPicture("A drawing from Sam", image: image, emoji: "👀", paper: paper) }

    @Test func itFitsItsSquareWholeAndThePaperFillsIt() throws {
        #expect(try ink(picture(wide).padding(10)) == CGRect(x: 10, y: 16.5, width: 26, height: 13))
        #expect(try ink(picture(wide, paper: paper).padding(10)) == CGRect(x: 10, y: 10, width: 26, height: 26))
        #expect(try ink(picture(nil, paper: paper).padding(10)) { $3 > 8 && $1 > 200 && $0 < 60 && $2 < 60 }.isNull, "paper behind the emoji")
    }

    @Test(arguments: ["👀", "🖼️", "👩🏽‍🚀", "🇵🇹"]) func theEmojiIsAsBigAsItsSquare(_ emoji: String) throws {
        for side in [26.0, 40, 64, 112] {
            let view = OuroPicture("A drawing from Sam", image: nil, emoji: emoji).environment(\.ouroPictureFillsItsPlace, true).frame(width: side, height: side).padding(20)
            let box = try ink(view)
            #expect(box.minX >= 19 && box.minY >= 19 && box.maxX <= side + 21 && box.maxY <= side + 21, "\(emoji) leaves its \(side)-point square: \(box)")
            #expect(max(box.width, box.height) >= side * 0.8, "\(emoji) is small in its \(side)-point square: \(box)")
            #expect(abs(box.midX - (20 + side / 2)) < side * 0.06 && abs(box.midY - (20 + side / 2)) < side * 0.06, "\(emoji) is off its middle: \(box)")
        }
    }

    /// The paper shows above and below it, at the square's full width.
    private let strip = OuroPictureImage(PictureImageTests.file(.png, 64, 8))!

    private func row(_ size: OuroItemMediaSize, _ type: DynamicTypeSize = .large) throws -> CGRect {
        try ink(OuroItem("Maya", mediaSize: size) { picture(strip, paper: paper) } actions: { EmptyView() }.frame(width: 320).dynamicTypeSize(type)) { $3 > 8 && $1 > 200 && $0 < 60 && $2 < 60 }
    }

    @Test func anItemsMediaSizesItAndItsIconTileDoesNot() throws {
        for size in [OuroItemMediaSize.sm, .md, .lg] { #expect(try row(size).width == OuroItemMetrics.mediaSide(size)) }
        #expect(try row(.icon).width == OuroPictureMetrics.text)
        // Above the words, in a place wider than it is tall, it is still whole.
        let lifted = try row(.lg, .accessibility3)
        #expect(lifted.width == lifted.height && lifted.midX == 160, "\(lifted)")
    }
}
