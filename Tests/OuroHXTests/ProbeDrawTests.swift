#if os(iOS)
import SwiftUI
import Testing
@testable import OuroHX

@MainActor @Suite struct ProbeDrawTests {
    @Test func draw() throws {
        let view = VStack(spacing: 24) {
            ForEach([OuroButtonVariant.plain, .soft, .solid], id: \.self) { variant in
                OuroButton("Add everything to the shopping list", variant: variant) {}.disabled(variant == .plain)
                OuroButton("Save", variant: variant) {}.disabled(variant == .plain)
            }
        }
        .padding(24).frame(width: 390).background(Color.white)
        .ouroTheme(.cookbook).environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .accessibility5)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let name = ProcessInfo.processInfo.environment["PROBE_NAME"] ?? "with"
        try #require(renderer.uiImage?.pngData()).write(to: URL(fileURLWithPath: "/tmp/probe-\(name).png"))
    }
}
#endif
