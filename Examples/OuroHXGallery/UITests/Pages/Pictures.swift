import OuroHXTesting
import XCTest

final class PicturesPageClaims: GalleryPageClaims {
    override class var page: String { "pictures" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // An image named by its label, whether its emoji or the picture shows.
        for name in ["A drawing from Sam", "A sunset", "A face", "A drawing from Kim", "A drawing from Maya"] {
            XCTAssertTrue(app.images[name].exists, "pictures: no image named \"\(name)\"")
        }
        let size = app.images["A drawing from Maya"].frame.size
        app.buttons["Save the drawing"].tap()
        XCTAssertTrue(app.images["A drawing from Maya"].waitForExistence(timeout: 4), "pictures: the picture lost its name")
        XCTAssertEqual(app.images["A drawing from Maya"].frame.size, size, "pictures: the picture isn't as big as its emoji")
    }

    /// An emoji's colours are its own, and it is as big as the picture it waits for, which a row's size sets. VoiceOver reads the
    /// label in its place, but XCUITest lists it too, so the audit judges it as text. `PictureTests` checks that it fits its square.
    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in ["🎨", "🖍️"].contains(issue.element?.label) && [.contrast, .dynamicType, .textClipped].contains(issue.auditType) }
    }
}
