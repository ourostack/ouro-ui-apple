import UserNotifications

/// Not main-actor code: Darwin notifications may arrive on any thread, so the callback hops to the main queue itself.
private let galleryBannerAsked: CFNotificationCallback = { _, _, _, _, _ in
    DispatchQueue.main.async { MainActor.assumeIsolated { GalleryBanner.send() } }
}

/// `-banner 1`: each time the UI test posts the Darwin notification `name`, the gallery sends a notification, shown as a
/// banner over the page, as a system notification can arrive over a page while the accessibility audit reads it. The
/// first asks iOS for permission, and its banner comes once the prompt is answered, however late a busy simulator shows
/// it (#326). ComponentClaimTests' `testTheAuditWaitsOutASystemBanner` uses it; without the argument the gallery never
/// asks.
@MainActor final class GalleryBanner: NSObject, UNUserNotificationCenterDelegate {
    static let name = "bot.ouro.hx.gallery.banner"
    private static var shared: GalleryBanner?

    static func start() {
        guard UserDefaults.standard.bool(forKey: "banner"), shared == nil else { return }
        let banner = GalleryBanner()
        shared = banner
        UNUserNotificationCenter.current().delegate = banner
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(banner).toOpaque(),
                                        galleryBannerAsked, name as CFString, nil, .deliverImmediately)
    }

    static func send() {
        guard shared != nil else { return }
        Task.detached {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Gallery"
            content.body = "A banner over the page"
            try? await center.add(UNNotificationRequest(identifier: "gallery.banner", content: content, trigger: nil))
        }
    }

    /// Shown as a banner while the gallery is in front, where an app's own notifications otherwise stay silent.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}
