import CoreGraphics
@testable import OuroHX
import Testing

/// A sheet opened in a book with no fold reader around it is a system sheet across the fold. The kit says so.
@Suite struct BookSheetFaultTests {
    private let book = OuroFoldPosture.book(OuroFoldSplit(first: CGRect(x: 0, y: 0, width: 452, height: 669), fold: CGRect(x: 452, y: 0, width: 48, height: 669),
                                                          second: CGRect(x: 500, y: 0, width: 451, height: 669), source: .hardware))

    @Test func aBookWithNoFoldReaderIsReported() throws {
        let message = try #require(OuroBookSheetFault.message(modifier: ".ouroFoldSheet", posture: book, insideReader: false))
        #expect(message.contains(".ouroFoldSheet"))
        #expect(message.contains("OuroFoldReader"))
        #expect(message.contains("Fix:"))
    }

    @Test func aBookInsideAFoldReaderIsFine() {
        #expect(OuroBookSheetFault.message(modifier: ".ouroSheet", posture: book, insideReader: true) == nil)
    }

    @Test func noBookIsFineWithOrWithoutAFoldReader() {
        for posture in [OuroFoldPosture.single, .closed] {
            #expect(OuroBookSheetFault.message(modifier: ".ouroSheet", posture: posture, insideReader: false) == nil)
            #expect(OuroBookSheetFault.message(modifier: ".ouroSheet", posture: posture, insideReader: true) == nil)
        }
    }
}
