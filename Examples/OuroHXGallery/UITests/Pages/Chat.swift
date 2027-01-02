import OuroHX
import OuroHXTesting
import UIKit
import XCTest

final class ChatPageClaims: GalleryPageClaims {
    override class var page: String { "chat" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A reaction is a toggle button named with its count; pressing it adds the person's own.
        let like = app.buttons["Like, 2"]
        XCTAssertTrue(like.exists, "chat: the reaction is not named with its count")
        like.tap()
        let updated = app.buttons["Like, 3"]
        XCTAssertTrue(updated.exists, "chat: pressing a reaction does not add the person's own")
        XCTAssertTrue(updated.isSelected, "chat: pressing a reaction does not mark it selected")
        // A reply's Markdown is read as its words, its link is a link, and its code can be copied.
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '**' OR label CONTAINS '```' OR label CONTAINS ']('")).count, 0, "chat: Markdown's own marks are read out")
        XCTAssertTrue(app.links["the bread notes"].exists, "chat: a link in a reply is not a link")
        XCTAssertTrue(app.buttons["Copy code"].exists, "chat: code in a reply cannot be copied")
        // A send that is taking a while says so, and one that failed says so with a way on; Retry sends it again.
        XCTAssertTrue(app.images["Sending"].exists, "chat: a message on its way does not say so")
        XCTAssertTrue(app.staticTexts["Not sent"].exists, "chat: a message that failed does not say so")
        XCTAssertTrue(app.buttons["Delete"].exists, "chat: a message that failed cannot be deleted")
        XCTAssertTrue(app.staticTexts["May not have been sent"].exists, "chat: a message that may not have gone does not say so")
        XCTAssertEqual(app.buttons.matching(identifier: "Retry").count, 1, "chat: only a message that did not go offers Retry")
        app.buttons["Retry"].tap()
        XCTAssertTrue(app.staticTexts["Not sent"].waitForNonExistence(timeout: 5), "chat: Retry leaves the message marked not sent")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN %@", "Message Ouro", [XCUIElement.ElementType.textField, .textView].map(\.rawValue)))
        XCTAssertTrue(field.firstMatch.exists, "chat: the message box is not named")
        // The composer's Send waits for words.
        XCTAssertFalse(app.buttons["Send"].isEnabled, "chat: Send works with nothing written")
    }

    /// Avatar initials (`O`) sit in a fixed-size tile (`AvatarsPageClaims.excuse`). Reaction emojis (`👍`, `❤️`) are
    /// Apple Color Emoji bitmaps whose built-in yellow and red artwork fails Xcode's pixel-contrast audit on muted
    /// fills; `OuroReactionBarPalette` enforces 5:1/7:1 on the count text (`ChatSurfaceTests`), and `afterAudit` checks
    /// the count's pixels on screen.
    private static let reactionContrastLabels: Set<String> = ["👍", "❤️", "2", "Like, 2", "Heart"]

    @MainActor override class func excuse(_ app: XCUIApplication) -> ((XCUIAccessibilityAuditIssue) -> Bool)? {
        { issue in
            if issue.auditType == .dynamicType,
               issue.element?.label.range(of: "^[A-Z]{1,2}$", options: .regularExpression) != nil {
                return true
            }
            if issue.auditType == .contrast,
               let label = issue.element?.label,
               reactionContrastLabels.contains(label) {
                return true
            }
            return false
        }
    }

    /// What the reaction contrast excuse could hide: the reaction's numeric count reads at 5:1 on its pill fill. Then the
    /// composer's placeholder.
    @MainActor override class func afterAudit(_ app: XCUIApplication, _ run: GalleryAuditRun) {
        defer {
            let box = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN %@", "Message Ouro", [XCUIElement.ElementType.textField, .textView].map(\.rawValue)))
            ComponentClaimTests.checkPlaceholder(of: box.firstMatch, in: app, run.name)
        }
        let like = app.buttons["Like, 2"]
        guard like.exists, app.windows.firstMatch.frame.contains(like.frame) else { return }
        let frame = like.frame
        let countRect = CGRect(x: frame.minX + frame.width * 0.58, y: frame.minY + 8, width: frame.width * 0.42 - 6, height: frame.height - 16)
        let ratio = ComponentClaimTests.inkContrast(app.windows.firstMatch.screenshot().image, in: countRect)
        XCTAssertGreaterThanOrEqual(ratio, 5, "\(run.name): reaction count reads at \(ratio):1")
    }
}
