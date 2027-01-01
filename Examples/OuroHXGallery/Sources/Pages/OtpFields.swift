import OuroHX
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

final class OtpFieldsGalleryPage: GalleryComponentPage {
    override class var page: String { "otpfields" }
    override class var title: String { "One-time codes" }
    override class var aliases: [String] { ["otpfield", "otp-field"] }
    @MainActor override class var content: AnyView {
        #if canImport(UIKit)
        if UserDefaults.standard.bool(forKey: "typist") { return AnyView(OtpTypistPage()) }
        #endif
        return AnyView(OtpFieldsPage())
    }
}

/// A sign-in's code, which says when the last digit lands and can be cleared or filled in by the app, and a short code
/// that is always wrong, so it clears as it completes.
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
            OuroButton("Fill in the code", variant: .soft) { code = "246 810" }
            OuroOtpField("Pairing code", text: $pin, length: 4, error: "That code has expired. Ask for a new one.") { _ in
                checks += 1
                pin = ""
            }
        }
    }
}

#if canImport(UIKit)
/// `-typist 1`: types into code fields from inside the app, so no key can be lost on its way, with gaps between the keys that
/// a UI test can't make on purpose. The second field's app clears each code as it completes.
struct OtpTypistPage: View {
    @State private var code = ""
    @State private var pin = ""
    @State private var sent: [String] = []
    @State private var result = ""

    private static let digits = "01234567890123456789"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OuroOtpField("Long code", text: $code, length: Self.digits.count)
            OuroOtpField("Wrong code", text: $pin, length: 4) { code in
                sent.append(code)
                pin = ""
            }
            OuroButton("Type letters between the digits") {
                Task { await type(Self.digits.map { "\($0)x" }.joined(), into: 0) { $0 == Self.digits && code == Self.digits } }
            }
            OuroButton("Type two wrong codes") {
                Task { await type("12345678", into: 1) { $0.isEmpty && pin.isEmpty && sent == ["1234", "5678"] } }
            }
            Text(result)
        }
    }

    private func type(_ keys: String, into place: Int, times: Int = 60, _ right: (String) -> Bool) async {
        result = ""
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let fields = windows.flatMap(find)
        guard fields.indices.contains(place) else { return result = "No field to type into" }
        let field = fields[place]
        field.becomeFirstResponder()
        try? await Task.sleep(for: .seconds(1))
        var wrong: [String] = []
        for time in 0..<times {
            (code, pin, sent) = ("", "", [])
            try? await Task.sleep(for: .milliseconds(100))
            let longest = [200, 2000, 20000][time % 3]
            await withCheckedContinuation { done in
                Thread.detachNewThread {
                    for key in keys {
                        DispatchQueue.main.async { MainActor.assumeIsolated { field.insertText(String(key)) } }
                        usleep(.random(in: 0...UInt32(longest)))
                    }
                    DispatchQueue.main.async { done.resume() }
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
            let shown = field.text ?? ""
            if !right(shown) { wrong.append("keys up to \(longest) µs apart left \"\(shown)\", the app \(code)\(pin) \(sent)") }
        }
        result = "Wrong \(wrong.count) of \(times). \(wrong.joined(separator: "; "))"
    }

    private func find(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(find)
    }
}
#endif
