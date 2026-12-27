import Foundation
@testable import OuroHX
import SwiftUI
import Testing

/// The first time SwiftUI compares a type of environment value, it works out the type's layout on another thread, and
/// compares raw bytes until that is done. Unused bytes between fields hold anything, so a value with some can be called
/// changed when it isn't, `Equatable` or not, and every view that reads it is built again. A pushed page whose toolbar
/// then changes what is around it can go round and round (#598). So what the kit stores has no unused bytes.
@MainActor @Suite struct EnvironmentValuesTests {
    /// Copies `value` over two different backgrounds: only the bytes its fields don't own still differ. (A value of
    /// nothing but numbers is copied whole, gaps and all, so `wholeWords` says what this can't.)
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

    /// Every value of the kit's that a view can read, as it is stored.
    private var stored: [String: Int] {
        var values = EnvironmentValues()
        values.ouroToast = OuroToaster(OuroToastModel())
        values.ouroTheme = OuroTokens.theme(.cookbook)
        values.ouroAction = OuroTokens.theme(.cookbook).action
        let split = OuroFoldSplit(first: CGRect(x: 0, y: 0, width: 452, height: 669), fold: .zero, second: .zero, source: .hardware)
        return [
            "ouroToast": Self.unusedBytes(values.ouroToast),
            "ouroStoredTheme": Self.unusedBytes(values.ouroStoredTheme),
            "ouroColors": Self.unusedBytes(values.ouroColors),
            "ouroAction": Self.unusedBytes(values.ouroAction),
            "ouroFoldSheetClose": Self.unusedBytes(values.ouroFoldSheetClose),
            "ouroFoldPosture": Self.unusedBytes(OuroFoldPosture.book(split)),
            "ouroTouchTarget": Self.unusedBytes(values.ouroTouchTarget),
            "ouroArrivals": Self.unusedBytes(values.ouroArrivals),
            "ouroCheckboxPressed": Self.unusedBytes(values.ouroCheckboxPressed),
            "ouroButtonFillsWidth": Self.unusedBytes(values.ouroButtonFillsWidth),
        ]
    }

    @Test func noValueHasUnusedBytes() {
        for (name, unused) in stored.sorted(by: { $0.key < $1.key }) {
            #expect(unused == 0, "\(name) has \(unused) unused bytes, so SwiftUI can call it changed when it isn't. Fix: store whole words, or one class reference, as OuroToaster and OuroStoredTheme do.")
        }
        struct Gap { var on: Bool; var model: OuroToastModel }
        #expect(Self.unusedBytes(Gap(on: true, model: OuroToastModel())) == 7, "the check no longer sees a gap")
    }

    /// A new public value joins the check above.
    @Test func everyPublicValueIsChecked() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/OuroHX")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let declared = try files.flatMap { try String(contentsOf: $0, encoding: .utf8).matches(of: /@Entry public var (\w+)/).map { String($0.1) } }
        #expect(!declared.isEmpty)
        #expect(Set(declared).subtracting(stored.keys) == [], "add these to `stored`")
    }

    /// Built again, the toaster hands out the same bytes, so its readers stay as they are.
    @Test func aToasterIsTheSameHoweverOftenItIsMade() {
        let model = OuroToastModel()
        func bytes(_ toaster: OuroToaster) -> [UInt8] { withUnsafeBytes(of: toaster) { Array($0) } }
        #expect(bytes(OuroToaster(model)) == bytes(OuroToaster(model)))
        #expect(OuroToaster(model).isInstalled)
        #expect(!EnvironmentValues().ouroToast.isInstalled)
    }

    @Test func aThemeComesBackAsItWasSet() {
        for name in OuroThemeName.allCases {
            let theme = OuroTokens.theme(name)
            var values = EnvironmentValues()
            values.ouroTheme = theme
            #expect(String(reflecting: values.ouroTheme) == String(reflecting: theme))
        }
        var values = EnvironmentValues()
        let pearl = OuroTokens.theme(.pearl)
        for corner in [nil, 0, 9999] as [Double?] {
            values.ouroTheme = OuroTheme(name: .pearl, light: pearl.light, dark: pearl.dark, radius: 3, heading: ["Georgia"], controlRadius: corner)
            #expect(values.ouroTheme.controlRadius == corner)
        }
    }
}
