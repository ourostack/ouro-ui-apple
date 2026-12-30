import OuroApp
import UserNotifications

/// Keeps each push for the app's shared code, which gets it at once if the app is running, or when it next opens.
final class PushExtension: UNNotificationServiceExtension {
    override func didReceive(_ request: UNNotificationRequest, withContentHandler show: @escaping (UNNotificationContent) -> Void) {
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.bot.ouro.app-example"),
           let push = try? OuroAppValue(foundation: request.content.userInfo) {
            let store = OuroAppStore(folder: folder.appending(path: "List"), keychainService: "bot.ouro.app-example")
            _ = try? store.leaveErrand(["push": push])
        }
        show(request.content)
    }
}
