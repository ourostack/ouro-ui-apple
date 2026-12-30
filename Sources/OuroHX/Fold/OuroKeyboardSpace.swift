import SwiftUI

/// Whether the keyboard has gone, from what iOS says about it.
struct OuroKeyboardPresence: Equatable {
    enum News { case willShow, willHide, didHide }
    /// The keyboard went and hasn't come back. False until it is first seen to go.
    private(set) var gone = false
    /// True until a keyboard is seen to come, so one already on its way out when this started listening counts too.
    private var going = true

    mutating func hear(_ news: News) {
        switch news {
        case .willShow: gone = false; going = false
        case .willHide: going = true
        // Moving from field to field can say "will show" before the last "did hide".
        case .didHide: gone = going
        }
    }

    /// Whether a sheet should take back the keyboard's space: it still has room for a keyboard that has gone. Once taken
    /// back, the room no longer shows, so it stays so until a keyboard comes.
    func leftSpace(below inset: CGFloat, already: Bool) -> Bool {
        gone && (already || inset > OuroSheetMetrics.keyboardInset)
    }
}

/// Lays a sheet's content out as if the keyboard's space weren't there, when `takesBack` is true. The content fills the
/// sheet first: SwiftUI gives safe area back only to what reaches it, so content shorter than its sheet would stay where
/// the keyboard had pushed it. It is centred, as a sheet does itself.
struct OuroSpaceTakenBack: ViewModifier {
    let takesBack: Bool
    var regions: SafeAreaRegions = .keyboard
    var onInset: (CGFloat) -> Void = { _ in }

    func body(content: Content) -> some View {
        content
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .ignoresSafeArea(regions, edges: takesBack ? .bottom : [])
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { onInset($0) }
    }
}

#if os(iOS)
import UIKit

/// The keyboard's presence for the whole app: a sheet built again as a Duo folds can miss the news itself.
@MainActor @Observable private final class OuroKeyboardWatch {
    static let shared = OuroKeyboardWatch()
    private(set) var presence = OuroKeyboardPresence()

    private init() {
        hear(UIResponder.keyboardWillShowNotification, .willShow)
        hear(UIResponder.keyboardWillHideNotification, .willHide)
        hear(UIResponder.keyboardDidHideNotification, .didHide)
    }

    private func hear(_ name: Notification.Name, _ news: OuroKeyboardPresence.News) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                var next = self.presence
                next.hear(news)
                if next != self.presence { self.presence = next }
            }
        }
    }
}

/// Takes back the space SwiftUI can keep for the keyboard after an iPhone Duo is shut and the keyboard has gone, which
/// left a sheet's content squeezed to nothing (#868). A sheet with no such space is left alone.
struct OuroKeyboardSpace: ViewModifier {
    @State private var inset: CGFloat = 0
    @State private var takesBack = false

    func body(content: Content) -> some View {
        let presence = OuroKeyboardWatch.shared.presence
        content
            .modifier(OuroSpaceTakenBack(takesBack: takesBack) { inset = $0; judge() })
            .onChange(of: presence) { judge() }
    }

    private func judge() {
        let now = OuroKeyboardWatch.shared.presence.leftSpace(below: inset, already: takesBack)
        if now != takesBack { takesBack = now }
    }
}
#endif
