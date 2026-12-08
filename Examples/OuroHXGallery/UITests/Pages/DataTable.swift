import OuroHX
import OuroHXTesting
import XCTest

final class TablePageClaims: GalleryPageClaims {
    override class var page: String { "table" }

    @MainActor override class func voiceOver(_ app: XCUIApplication) {
        // A sortable header says it is not sorted, and sorts when pressed.
        let minutes = app.buttons["Minutes"]
        XCTAssertTrue(minutes.exists, "table: the sortable header is not a button")
        XCTAssertEqual(minutes.value as? String, "Not sorted", "table: the header's value is \(String(describing: minutes.value))")
        minutes.tap()
        XCTAssertEqual(minutes.value as? String, "Sorted ascending", "table: pressing a header does not sort")
    }
}
