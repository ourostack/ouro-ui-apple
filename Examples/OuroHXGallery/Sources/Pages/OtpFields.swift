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
        if UserDefaults.standard.bool(forKey: "covered") { return AnyView(OtpCoveredPage()) }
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
/// a UI test can't make on purpose. The second field's app clears each code as it completes, and the third's keeps it a moment late.
struct OtpTypistPage: View {
    @State private var code = ""
    @State private var pin = ""
    @State private var late = ""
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
            OuroOtpField("Late code", text: Binding(get: { late }, set: { new in Task { late = new } })) { sent.append($0) }
            OuroButton("Type letters between the digits") {
                Task { await type(Self.digits.map { "\($0)x" }.joined(), into: 0) { $0 == Self.digits && code == Self.digits } }
            }
            OuroButton("Type two wrong codes") {
                Task { await type("12345678", into: 1) { $0.isEmpty && pin.isEmpty && sent == ["1234", "5678"] } }
            }
            OuroButton("Type a code kept late") {
                Task { await type("123456", into: 2, gaps: [100_000...100_000]) { $0 == "123456" && late == "123456" && sent == ["123456"] } }
            }
            Text(result)
        }
    }

    private func type(_ keys: String, into place: Int, gaps: [ClosedRange<UInt32>] = [0...200, 0...2000, 0...20000], _ right: (String) -> Bool) async {
        result = ""
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let fields = windows.flatMap(find)
        guard fields.indices.contains(place) else { return result = "No field to type into" }
        let field = fields[place]
        field.becomeFirstResponder()
        try? await Task.sleep(for: .seconds(1))
        var wrong: [String] = []
        let times = gaps.count * 20
        for time in 0..<times {
            (code, pin, late, sent) = ("", "", "", [])
            try? await Task.sleep(for: .milliseconds(100))
            let gap = gaps[time % gaps.count]
            await withCheckedContinuation { done in
                Thread.detachNewThread {
                    for key in keys {
                        DispatchQueue.main.async { MainActor.assumeIsolated { field.insertText(String(key)) } }
                        usleep(.random(in: gap))
                    }
                    DispatchQueue.main.async { done.resume() }
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
            let shown = field.text ?? ""
            if !right(shown) { wrong.append("keys \(gap) µs apart left \"\(shown)\", the app \(code)\(pin)\(late) \(sent)") }
        }
        result = "Wrong \(wrong.count) of \(times). \(wrong.joined(separator: "; "))"
    }

    private func find(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(find)
    }
}

/// `-covered 1`: a screen full of code fields behind a sheet's own fields.
struct OtpCoveredPage: View {
    @State private var code = ""
    @State private var name = ""
    @State private var pairing = ""
    @State private var open = false

    var body: some View {
        VStack(spacing: 0) {
            OuroButton("Pair a speaker") { open = true }
            ForEach(0..<8, id: \.self) { OuroOtpField("Code \($0)", text: $code) }
        }
        .sheet(isPresented: $open) {
            VStack(spacing: 20) {
                Text("Behind: \(code.isEmpty ? "nothing" : code)")
                OuroTextField("Name", text: $name)
                OuroOtpField("Pairing code", text: $pairing)
            }
            .padding()
        }
    }
}
#endif
