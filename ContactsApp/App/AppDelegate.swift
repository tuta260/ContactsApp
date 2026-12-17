import AppKit
import Foundation
import Observation
import UserNotifications

/// What the "Pick a date…" sheet is pushing back.
enum SnoozeTarget: Identifiable, Hashable {
    case person(String)   // contact match key
    case custom(String)   // custom reminder UUID

    var id: String {
        switch self {
        case .person(let key): "person.\(key)"
        case .custom(let key): "custom.\(key)"
        }
    }
}

/// Lets things outside the main window (notifications, the menu bar) open
/// the window on a given tab or sheet.
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var requestedTab: AppTab?
    /// Set to show the date picker for pushing something back.
    var snoozeTarget: SnoozeTarget?

    /// Captured from a SwiftUI view that is always alive (the menu bar icon),
    /// so code outside SwiftUI can reopen the main window.
    @ObservationIgnored var openMainWindowAction: (() -> Void)?

    func showMainWindow() {
        openMainWindowAction?()
        NSApp.activate()
    }
}

/// Shows reminders even while the app is in front, and handles the buttons.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let kind = (info["kind"] as? String).flatMap(ReminderKind.init(rawValue:))
        let key = info["key"] as? String
        await MainActor.run {
            CheckInEngine.shared.handleNotification(action: action, kind: kind, key: key)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The delegate must be set before launch finishes so a notification
    /// button that launched the app is still delivered.
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        CheckInEngine.shared.start()
    }

    /// Clicking the Dock icon brings the window back after it was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { AppRouter.shared.showMainWindow() }
        return true
    }
}
