import OuroFeel
import OuroHXTesting
import XCTest

@MainActor func say(_ s: String) { print("SEE| " + s.replacingOccurrences(of: "\n", with: "\nSEE|   ")) }

@MainActor class Base: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    func open(_ page: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-page", page] + more; app.launch(); return app
    }
    func keep(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "SEE-" + name; a.lifetime = .keepAlways; add(a)
    }
    func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
}

final class AvatarLook: Base {
    /// In each avatar's middle, the share of points that differ from the avatar's own fill (its left middle).
    func look(_ app: XCUIApplication, _ when: String) {
        let cg = XCUIScreen.main.screenshot().image.cgImage!, scale = CGFloat(cg.width) / app.frame.width
        var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let c = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        let images = app.images.allElementsBoundByIndex.map { ($0.label, $0.frame) }
        for id in ["symbol", "symbol-square", "symbol-agent", "initials", "symbol-named", "picture", "nothing", "late"] {
            let y = any(app, "row." + id).frame.midY
            guard let (label, f) = images.min(by: { abs($0.1.midY - y) < abs($1.1.midY - y) }), abs(f.midY - y) < 20 else { say("\(when) \(id): no avatar found"); continue }
            func at(_ x: CGFloat, _ y: CGFloat) -> [Int] { let i = (Int(y * scale) * cg.width + Int(x * scale)) * 4; return [Int(px[i]), Int(px[i + 1]), Int(px[i + 2])] }
            let fill = at(f.minX + f.width * 0.08, f.midY)
            var marked = 0, all = 0
            for a in 0..<60 { for b in 0..<60 {
                let p = at(f.minX + f.width * (0.2 + 0.01 * CGFloat(a)), f.minY + f.height * (0.2 + 0.01 * CGFloat(b)))
                all += 1; if zip(p, fill).contains(where: { abs($0 - $1) > 40 }) { marked += 1 }
            } }
            say("\(when) \(id): mark \(marked * 100 / all)% fill \(fill) says \"\(label)\" size \(Int(f.width))")
        }
        keep("avatar-" + when)
    }
    func testAvatars() throws {
        for dark in ["0", "1"] {
            let app = open("avatar", ["-dark", dark]); sleep(3)
            look(app, dark == "1" ? "dark" : "light")
            app.buttons["Name arrives"].tap(); sleep(1)
            look(app, dark == "1" ? "dark-after" : "light-after")
        }
    }
}
