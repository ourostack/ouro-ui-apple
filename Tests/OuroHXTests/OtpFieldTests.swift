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
}
