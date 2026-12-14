import UIKit
import XCTest

/// Buttons' shapes, shot for a side-by-side with web's and measured.
///
/// A plain md button ("Save recipe", no icon, not full width) is shot in Pearl and Cookbook, light and dark. Each shot
/// is the button with 8 points around it, at the simulator's scale, attached as `button-shape-<theme>-<scheme>`.
/// Pearl's corner is its 18pt squircle; Cookbook's is a squircle capsule, core's 9999px control radius capped at half
/// the height. The corner itself is pinned in ComponentTests (`cookbooksPrimaryButtonIsACapsule`); this test only
/// shoots it.
///
/// The gallery's icon-only buttons are measured in every theme (#320), and each theme's row is attached as
/// `button-icon-only-<theme>`.
@MainActor
final class ButtonShapeShotsTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testAPlainButtonInEachTheme() throws {
        for theme in ["pearl", "cookbook"] {
            for scheme in ["light", "dark"] { try shoot(theme: theme, scheme: scheme) }
        }
    }

    /// An icon-only button is drawn as web draws one: no padding at its sides, and at least as wide as it is tall, so
    /// its symbol sits in a square, or in a circle where the corners are half the height. On a touch screen a small one
    /// is drawn 34 points square, and its target still reaches 44 points each way, centred on it.
    func testAnIconOnlyButtonIsDrawnSquareInEachTheme() throws {
        for theme in ["pearl", "abyss", "brass", "chart", "cookbook", "coral"] { try measureIconOnly(theme: theme) }
    }

    /// The gallery's icon-only row: each button's identifier, the side of the square it is drawn as on a touch screen
    /// (`OuroButtonSize.visualHeight`: 34 points small, 50 medium, 56 large) and the side of its target. A plain
    /// button draws only its symbol, so only its target is measured.
    private static let iconOnly: [(id: String, drawn: CGFloat?, target: CGFloat)] = [
        ("button.icon.small", 34, 44), ("button.icon.medium", 50, 50), ("button.icon.large", 56, 56),
        ("button.icon.pill", 50, 50), ("button.icon.plain", nil, 50),
    ]

    private func measureIconOnly(theme: String) throws {
        let app = XCUIApplication()
        // `-demo icons` puts the icon-only row first, on screen at launch.
        app.launchArguments = ["-theme", theme, "-page", "buttons", "-open", "0", "-scheme", "light", "-demo", "icons"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["button.icon.small"].waitForExistence(timeout: 30), "\(theme): no icon-only row")
        let image = Self.stillScreen().image
        var row = CGRect.null
        for (id, drawn, target) in Self.iconOnly {
            let frame = app.buttons[id].frame
            row = row.union(frame)
            XCTAssertEqual(frame.width, target, accuracy: 0.5, "\(theme): \(id)'s target is \(frame.width) wide")
            XCTAssertEqual(frame.height, target, accuracy: 0.5, "\(theme): \(id)'s target is \(frame.height) tall")
            guard let drawn else { continue }
            let box = try XCTUnwrap(Self.drawnBox(image, around: frame), "\(theme): \(id) drew nothing")
            XCTAssertEqual(box.width, drawn, accuracy: 1, "\(theme): \(id) is drawn \(box.width) wide")
            XCTAssertEqual(box.height, drawn, accuracy: 1, "\(theme): \(id) is drawn \(box.height) tall")
            XCTAssertEqual(box.midX, frame.midX, accuracy: 1, "\(theme): \(id) is drawn off its target's centre")
            XCTAssertEqual(box.midY, frame.midY, accuracy: 1, "\(theme): \(id) is drawn off its target's centre")
        }
        try attach(image, row.insetBy(dx: -8, dy: -8), name: "button-icon-only-\(theme)")
    }

    private func shoot(theme: String, scheme: String) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-theme", theme, "-page", "buttons", "-open", "0", "-scheme", scheme, "-demo", "shape"]
        app.launch()
        defer { app.terminate() }
        let button = app.buttons["button.shape"]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "\(theme) \(scheme): no plain button")
        let frame = button.frame
        // Native's md button is 50pt tall, against web's 44px: a deliberate difference (the one-book brief).
        XCTAssertEqual(frame.height, 50, accuracy: 0.5, "\(theme) \(scheme): the md button's height")
        try attach(app.screenshot().image, frame.insetBy(dx: -8, dy: -8), name: "button-shape-\(theme)-\(scheme)")
    }

    /// `rect` (points) of `image`, at the simulator's scale, attached as `name`.
    private func attach(_ image: UIImage, _ rect: CGRect, name: String) throws {
        let scale = image.scale
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        let cropped = try XCTUnwrap(image.cgImage?.cropping(to: pixels), "\(name): the crop fell outside the screen")
        let attachment = XCTAttachment(image: UIImage(cgImage: cropped, scale: scale, orientation: .up))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The screen once two shots half a second apart match, for at most `timeout` seconds, so a page still fading in
    /// after launch is never measured.
    private static func stillScreen(timeout: TimeInterval = 6) -> XCUIScreenshot {
        let deadline = Date().addingTimeInterval(timeout)
        var last = XCUIScreen.main.screenshot()
        while Date() < deadline {
            usleep(500_000)
            let now = XCUIScreen.main.screenshot()
            if now.pngRepresentation == last.pngRepresentation { return now }
            last = now
        }
        return last
    }

    /// The bounding box, in points, of whatever is drawn around `frame` in another colour than the page: each pixel
    /// within 4 points of it set against the page's colour, read 4 points outside its top-left corner. A pixel counts
    /// when one of its channels is more than 8 levels off, which a soft fill's 14% tint over the page is.
    static func drawnBox(_ image: UIImage, around frame: CGRect) -> CGRect? {
        guard let cg = image.cgImage else { return nil }
        let scale = image.scale
        let area = frame.insetBy(dx: -4, dy: -4)
        let r = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale).integral
        guard let crop = cg.cropping(to: r) else { return nil }
        let w = crop.width, h = crop.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        let page = (Int(px[0]), Int(px[1]), Int(px[2]))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let off = max(abs(Int(px[i]) - page.0), abs(Int(px[i + 1]) - page.1), abs(Int(px[i + 2]) - page.2))
                guard off > 8 else { continue }
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: r.minX / scale + CGFloat(minX) / scale, y: r.minY / scale + CGFloat(minY) / scale,
                      width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
    }
}
