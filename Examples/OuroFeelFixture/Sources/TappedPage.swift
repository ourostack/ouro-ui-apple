import SwiftUI
import UserNotifications

/// A tapped notification opens what it is about: here, the message it names. The bugs, by `-kind`: `lost` opens the app
/// and forgets the message, `crash` stops the app on the tap, `twice` shows the message twice, so which one is meant can't be told, and `async` is the form iOS 27 stops by itself
/// (ouro-ui-apple#664). `late` loses the message and stops eight seconds later, `brief` shows the message and stops two seconds later, `woken` stops only when the tap finds it in
/// the background, and `quits` goes a second after it leaves the screen. `remembers` is no bug: it opens where you left it.
struct TappedPage: View {
    @ObservedObject private var opened = Opened.shared

    var body: some View {
        NavigationStack {
            Text("Messages").accessibilityIdentifier("tapped.list")
                .navigationDestination(isPresented: Binding { opened.message != nil } set: { if !$0 { opened.message = nil } }) {
                    Text(opened.message ?? "").accessibilityIdentifier("tapped.message")
                    if opened.isTwice { Text(opened.message ?? "").accessibilityIdentifier("tapped.message") }
                }
        }
        .task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) }
    }
}

@MainActor private final class Opened: ObservableObject {
    static let shared = Opened()
    var isTwice = false
    var remembers = false { didSet { if remembers { message = UserDefaults.standard.string(forKey: "tapped.message") } } }
    @Published var message: String? { didSet { if remembers { UserDefaults.standard.set(message, forKey: "tapped.message") } } }
}

/// iOS starts a closed app with none of the test's arguments, so the last `-page tapped` is remembered for the tap.
@MainActor enum Tapped {
    private static var delegate: (any UNUserNotificationCenterDelegate)?

    static var isRemembered: Bool { UserDefaults.standard.string(forKey: "page") == nil && UserDefaults.standard.string(forKey: "tapped") != nil }

    static func start() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "page") == "tapped" { 
            let kind = defaults.string(forKey: "kind")
            defaults.set(bug ? kind ?? "lost" : kind == "remembers" ? "remembers" : "", forKey: "tapped")
        }
        guard defaults.string(forKey: "page") == "tapped" || isRemembered else { return }
        let kind = defaults.string(forKey: "tapped") ?? ""
        Opened.shared.remembers = kind == "remembers"
        Opened.shared.isTwice = kind == "twice"
        delegate = kind == "async" ? AsyncDelegate() : Delegate(kind: kind)
        UNUserNotificationCenter.current().delegate = delegate
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { wasAway = true }
            if kind == "quits" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } }
        }
    }

    private static var wasAway = false

    private final class Delegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
        private let kind: String
        init(kind: String) { self.kind = kind }

        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                                withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
            let message = response.notification.request.content.userInfo["message"] as? String
            Task { @MainActor [kind] in
                // Never a crash: XCTest ends the test of an app that crashed, sometimes before the check has judged it.
                if kind == "crash" || (kind == "woken" && wasAway) { exit(1) }
                if kind == "brief" { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(1) } }
                if kind == "late" { DispatchQueue.main.asyncAfter(deadline: .now() + 8) { exit(1) } }
                if kind != "lost", kind != "late" { Opened.shared.message = message }
                completionHandler()
            }
        }
    }

    private final class AsyncDelegate: NSObject, UNUserNotificationCenterDelegate {
        nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
            let message = response.notification.request.content.userInfo["message"] as? String
            await MainActor.run { Opened.shared.message = message }
        }
    }
}
