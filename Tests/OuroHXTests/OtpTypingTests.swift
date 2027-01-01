#if os(macOS)
import AppKit
import OuroHX
import SwiftUI
import Testing

/// Keys that reach a code field while it is being cleaned, in a Mac window. The gallery's `OtpFieldTests` does the same on an iPhone.
extension ReplayKitTests {
    /// #977: a digit typed just after a letter went with the letter.
    @Test func noDigitIsLostWhileACodeIsCleaned() async throws {
        try await ReplayWindow.runEvents()
        let app = CodePage.App()
        let stage = ReplayWindow(CodePage(app: app), size: CGSize(width: 700, height: 400))
        var wrong: [String] = []
        do {
            try await Task.sleep(for: .milliseconds(700))
            let field = try #require(Self.field(in: stage.window.contentView))
            for time in 0..<60 {
                app.code = ""
                try await Task.sleep(for: .milliseconds(100))
                stage.window.makeFirstResponder(field)
                let editor = try #require(field.currentEditor() as? NSTextView)
                let longest = [200, 2000, 20000][time % 3]
                await withCheckedContinuation { done in
                    Thread.detachNewThread {
                        for key in CodePage.digits.map({ "\($0)x" }).joined() {
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated { editor.insertText(String(key), replacementRange: NSRange(location: NSNotFound, length: 0)) }
                            }
                            usleep(.random(in: 0...UInt32(longest)))
                        }
                        DispatchQueue.main.async { done.resume() }
                    }
                }
                try await Task.sleep(for: .milliseconds(200))
                if app.code != CodePage.digits || editor.string != CodePage.digits {
                    wrong.append("keys up to \(longest) µs apart left \"\(editor.string)\", the app \(app.code)")
                }
            }
        } catch {
            await stage.close()
            throw error
        }
        await stage.close()
        #expect(wrong.isEmpty, "\(wrong.count) of 60: \(wrong.joined(separator: "; "))")
    }

    private static func field(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(field).first
    }
}

private struct CodePage: View {
    static let digits = "01234567890123456789"
    @MainActor @Observable final class App { var code = "" }
    @Bindable var app: App
    var body: some View { OuroOtpField("Code", text: $app.code, length: Self.digits.count).padding() }
}
#endif
