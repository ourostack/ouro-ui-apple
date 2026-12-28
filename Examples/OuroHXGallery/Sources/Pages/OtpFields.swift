import OuroHX
import SwiftUI

final class OtpFieldsGalleryPage: GalleryComponentPage {
    override class var page: String { "otpfields" }
    override class var title: String { "One-time codes" }
    override class var aliases: [String] { ["otpfield", "otp-field"] }
    @MainActor override class var content: AnyView { AnyView(OtpFieldsPage()) }
}

/// A sign-in's code, which says when the last digit lands and can be cleared for a new one, and a short code that was wrong.
struct OtpFieldsPage: View {
    @OuroKeptState private var code = ""
    @OuroKeptState private var pin = "4071"
    @State private var checks = 0
    @FocusState private var entering: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OuroOtpField("Sign-in code", text: $code, placeholder: "000000", description: "We sent it to cook@example.com.") { _ in checks += 1 }
                .focused($entering)
            Text(checks == 1 ? "Checked once" : "Checked \(checks) times")
            OuroButton("Send a new code", variant: .soft) {
                code = ""
                entering = true
            }
            OuroOtpField("Pairing code", text: $pin, length: 4, error: "That code has expired. Ask for a new one.")
        }
    }
}
