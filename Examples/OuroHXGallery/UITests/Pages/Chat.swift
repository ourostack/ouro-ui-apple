import OuroHX
import OuroHXTesting
import XCTest

final class ChatPageClaims: GalleryPageClaims {
    override class var page: String { "chat" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A reaction is a toggle named with its count; pressing it adds the person's own.
        let like = app.buttons["Like, 2"]
        XCTAssertTrue(like.exists, "chat: the reaction is not named with its count")
        like.tap()
        XCTAssertTrue(app.buttons["Like, 3"].exists, "chat: pressing a reaction does not add the person's own")
        // The composer's Send waits for words.
        XCTAssertFalse(app.buttons["Send"].isEnabled, "chat: Send works with nothing written")
    }
}
