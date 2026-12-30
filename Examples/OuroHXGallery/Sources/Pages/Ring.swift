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
    @State private var day = "Wednesday"

    var body: some View {
        VStack(spacing: 32) {
            sizes
            // Letters on the ring, and the whole name above it. Smaller, so both rings are whole on an iPhone's screen.
            OuroRing("Day", selection: $day, options: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"].map {
                OuroRingOption($0, mark: String($0.prefix(2)), value: $0)
            }, diameter: 220)
            .accessibilityIdentifier("ring.day")
        }
    }

    private var sizes: some View {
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
/// Asks the ring's real accessibility element to increment or decrement, as VoiceOver's swipe up and down do.
@MainActor private final class RingAccessibilityProbe {
    static let shared = RingAccessibilityProbe()
    static let increment = "bot.ouro.hx.gallery.ring.increment"
    static let decrement = "bot.ouro.hx.gallery.ring.decrement"

    private init() {
        for (name, posted) in [(Self.increment, ringIncrementPosted), (Self.decrement, ringDecrementPosted)] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, posted, name as CFString, nil, .deliverImmediately)
        }
    }

    func step(up: Bool) async {
        for _ in 0..<20 {
            if let element = ActionsRecord.roots.lazy.compactMap({ ActionsRecord.element("ring.size", in: $0) }).first {
                if up { element.accessibilityIncrement() } else { element.accessibilityDecrement() }
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

private let ringIncrementPosted: CFNotificationCallback = { _, _, _, _, _ in
    Task { @MainActor in await RingAccessibilityProbe.shared.step(up: true) }
}
private let ringDecrementPosted: CFNotificationCallback = { _, _, _, _, _ in
    Task { @MainActor in await RingAccessibilityProbe.shared.step(up: false) }
}
#endif
