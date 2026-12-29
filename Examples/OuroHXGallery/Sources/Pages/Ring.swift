import OuroHX
import SwiftUI
#if os(iOS)
import UIKit
#endif

final class RingGalleryPage: GalleryComponentPage {
    override class var page: String { "ring" }
    override class var title: String { "Ring" }
    @MainActor override class var content: AnyView { AnyView(RingPage()) }
}

struct RingPage: View {
    @State private var size = "Small"

    var body: some View {
        OuroRing("Size", selection: $size, options: [
            OuroRingOption("Small", value: "Small"),
            OuroRingOption("Medium", value: "Medium"),
            OuroRingOption("Large", value: "Large"),
            OuroRingOption("Extra large", value: "Extra large"),
        ])
        .accessibilityIdentifier("ring.size")
        #if os(iOS)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-ring-probe") { _ = RingAccessibilityProbe.shared }
        }
        #endif
    }
}

#if os(iOS)
/// Asks the ring's real accessibility element to increment, as VoiceOver does.
@MainActor private final class RingAccessibilityProbe {
    static let shared = RingAccessibilityProbe()
    static let increment = "bot.ouro.hx.gallery.ring.increment"

    private init() {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, ringIncrementPosted,
                                        Self.increment as CFString, nil, .deliverImmediately)
    }

    func increment() async {
        for _ in 0..<20 {
            if let element = ActionsRecord.roots.lazy.compactMap({ ActionsRecord.element("ring.size", in: $0) }).first {
                element.accessibilityIncrement()
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

private let ringIncrementPosted: CFNotificationCallback = { _, _, _, _, _ in
    Task { @MainActor in await RingAccessibilityProbe.shared.increment() }
}
#endif
