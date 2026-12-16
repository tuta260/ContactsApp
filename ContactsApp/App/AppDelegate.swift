import AppKit
import Foundation
import Observation
import UserNotifications

/// Lets things outside the main window (notifications, the menu bar) open
/// the window on a given tab or person.
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var requestedTab: AppTab?
    /// Set to open the message sheet for this person.
    var messageMatchKey: String?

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
        let matchKey = response.notification.request.content.userInfo["matchKey"] as? String
        await MainActor.run {
            CheckInEngine.shared.handleNotification(action: action, matchKey: matchKey)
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
