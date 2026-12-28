@testable import OuroHX
import Testing

@MainActor @Suite struct OtpFieldTests {
    @Test(arguments: [
        ("123 456", "123456"), ("123-456", "123456"), ("1234567", "123456"), ("Your code is 482913.", "482913"),
        ("١٢٣٤٥٦", "123456"), ("１２３", "123"), ("½²五", ""), ("", ""),
    ])
    func itKeepsTheCodesDigits(typed: String, code: String) {
        #expect(OuroOtpField.digits(in: typed, length: 6) == code)
    }

    @Test(arguments: [
        ("9123456", "123456"), ("1234567", "123456"), ("123456654321", "123456"), ("12345", "12345"), ("654321", "654321"),
    ])
    func oneDigitTooManyLeavesAFullCodeAlone(typed: String, code: String) {
        #expect(OuroOtpField.code(typed: typed, before: "123456", length: 6) == code)
    }

    @Test func aLongerCodePastedIntoAnUnfinishedOneIsCut() {
        #expect(OuroOtpField.code(typed: "1234567", before: "12", length: 6) == "123456")
    }
}
