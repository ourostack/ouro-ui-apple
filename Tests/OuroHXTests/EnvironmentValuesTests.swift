#if os(macOS)
import AppKit
#endif
import Foundation
@_spi(OuroMotionClock) @testable import OuroHX
import SwiftUI
import Testing

/// The first time SwiftUI compares a type of environment value, it works out the type's layout on another thread, and
/// compares raw bytes until that is done. Unused bytes between fields hold anything, so a value with some can be called
/// changed when it isn't, `Equatable` or not, and every view that reads it is built again. A pushed page whose toolbar
/// then changes what is around it can go round and round (#598). So what a view
/// reads has no unused bytes: SwiftUI compares what the key path returns, not what a computed value keeps behind it.
@MainActor @Suite struct EnvironmentValuesTests {
    /// Copies `value` over two different backgrounds: only the bytes its fields don't own still differ. It
    /// can't see a gap in a value of nothing but numbers, which Swift copies whole, gaps and all.
    static func unusedBytes<Value>(_ value: Value) -> Int {
        let size = MemoryLayout<Value>.size
        let copies = [UInt8(0x55), 0xAA].map { background in
            let copy = UnsafeMutableRawPointer.allocate(byteCount: max(size, 1), alignment: MemoryLayout<Value>.alignment)
            copy.initializeMemory(as: UInt8.self, repeating: background, count: size)
            withUnsafePointer(to: value) { _ = copy.initializeMemory(as: Value.self, from: $0, count: 1) }
            return copy
        }
        defer {
            for copy in copies {
                copy.assumingMemoryBound(to: Value.self).deinitialize(count: 1)
                copy.deallocate()
            }
        }
        return (0..<size).count { copies[0].load(fromByteOffset: $0, as: UInt8.self) != copies[1].load(fromByteOffset: $0, as: UInt8.self) }
    }

    /// Every value of the kit's that a view can read, as the view gets it.
    private var read: [String: Int] {
        var values = EnvironmentValues()
        values.ouroToast = OuroToaster(OuroToastModel())
        values.ouroTheme = OuroTokens.theme(.cookbook)
        values.ouroAction = OuroTokens.theme(.cookbook).action
        let split = OuroFoldSplit(first: CGRect(x: 0, y: 0, width: 452, height: 669), fold: .zero, second: .zero, source: .hardware)
        return [
            "ouroToast": Self.unusedBytes(values.ouroToast),
            "ouroTheme": Self.unusedBytes(values.ouroTheme),
            "ouroColors": Self.unusedBytes(values.ouroColors),
            "ouroAction": Self.unusedBytes(values.ouroAction),
            "ouroFoldSheetClose": Self.unusedBytes(values.ouroFoldSheetClose),
            "ouroFoldPosture": Self.unusedBytes(OuroFoldPosture.book(split)),
            "ouroTouchTarget": Self.unusedBytes(values.ouroTouchTarget),
            "ouroArrivals": Self.unusedBytes(values.ouroArrivals),
            "ouroCheckboxPressed": Self.unusedBytes(values.ouroCheckboxPressed),
            "ouroHeldPress": Self.unusedBytes(values.ouroHeldPress),
            "ouroButtonFillsWidth": Self.unusedBytes(values.ouroButtonFillsWidth),
        ]
    }

    @Test func noValueHasUnusedBytes() {
        for (name, unused) in read.sorted(by: { $0.key < $1.key }) where name != "ouroTheme" {
            #expect(unused == 0, "\(name) has \(unused) unused bytes, so SwiftUI can call it changed when it isn't. Fix: store whole words, or one class reference, as OuroToaster does.")
        }
        struct Gap { var on: Bool; var model: OuroToastModel }
        #expect(Self.unusedBytes(Gap(on: true, model: OuroToastModel())) == 7, "the check no longer sees a gap")
    }

    /// `OuroTheme` is core's, generated, so its unused bytes go there: ourostack/ouro-ui-core#272.
    /// Once a token bump brings that, delete this and the exception above. It passes either way, so the bump can land first.
    @Test func theThemeWaitsForCore() {
        withKnownIssue(isIntermittent: true) { #expect(read["ouroTheme"] == 0) }
    }

    /// A new public value joins the check above.
    @Test func everyPublicValueIsChecked() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/OuroHX")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let declared = try files.flatMap { file in
            try String(contentsOf: file, encoding: .utf8).matches(of: /(?ms)^[^\n]*\bextension EnvironmentValues \{$(.*?)^\}/)
                .flatMap { $0.1.matches(of: /public var (\w+)/).map { String($0.1) } }
        }
        #expect(!declared.isEmpty)
        #expect(Set(declared).subtracting(read.keys) == [], "add these to `read`")
    }

    @Test func aToasterIsInstalledOnlyUnderOne() {
        #expect(OuroToaster(OuroToastModel()).isInstalled)
        #expect(!EnvironmentValues().ouroToast.isInstalled)
    }
}

#if os(macOS)
/// A view that reads the toaster stays as it is when something else around it changes, and when the view with the
/// `.ouroToaster()` is built again, from the first change on (#598).
@MainActor @Suite struct ToasterReaderTests {
    @Observable final class Around { var word = 0; var root = 0 }
    final class Seen { var builds = 0; var installed = false }

    struct Reader: View {
        let seen: Seen
        @Environment(\.ouroToast) private var toast
        var body: some View {
            let _ = seen.builds += 1
            let _ = seen.installed = toast.isInstalled
            Text("Reads the toaster")
        }
    }

    struct Changing: View {
        let around: Around
        let seen: Seen
        var body: some View { Reader(seen: seen).environment(\.toasterTestWord, around.word) }
    }

    struct Root: View {
        let around: Around
        let seen: Seen
        var body: some View { Changing(around: around, seen: seen).ouroToaster(label: "Notifications \(around.root)") }
    }

    @Test func aReaderIsNotBuiltAgain() async throws {
        let around = Around(), seen = Seen()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Root(around: around, seen: seen))
        func settle() async throws {
            for _ in 0..<5 { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(10)) }
        }
        try await settle()
        let first = seen.builds
        #expect(first > 0 && seen.installed)
        for turn in 0..<20 {
            if turn.isMultiple(of: 2) { around.word += 1 } else { around.root += 1 }
            try await settle()
        }
        #expect(seen.builds == first)
    }
}

extension EnvironmentValues { @Entry fileprivate var toasterTestWord = 0 }
#endif
