import SwiftUI
import UIKit
import UserNotifications

/// Asks for notifications when told to, then shows the token APNs gave it, or why it gave none.
@main
struct FixtureApp: App {
    @UIApplicationDelegateAdaptor(FixtureDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup { FixtureView(push: delegate.push) }
    }
}

@MainActor @Observable
final class FixturePush {
    var token = "none"

    func ask() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { token = "error: not allowed"; return }
        UIApplication.shared.registerForRemoteNotifications()
    }
}

final class FixtureDelegate: NSObject, UIApplicationDelegate {
    let push = FixturePush()

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        push.token = deviceToken.map { String(format: "%02x", $0) }.joined()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        push.token = "error: \(error)"
    }
}

struct FixtureView: View {
    let push: FixturePush

    var body: some View {
        VStack(spacing: 24) {
            Button("Notify me") { Task { await push.ask() } }.accessibilityIdentifier("notify")
            Text(push.token).font(.footnote.monospaced()).accessibilityIdentifier("token")
        }
        .padding()
    }
}
