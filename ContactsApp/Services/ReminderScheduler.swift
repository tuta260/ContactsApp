import Foundation
import UserNotifications

/// One day's reminder: when it fires and who'll be due by then.
nonisolated struct DailyReminder: Sendable {
    let fireDate: Date
    let names: [String]
}

/// Schedules one notification per day for the next 30 days, each listing
/// who's due by then. The system delivers them even when the app is closed.
/// iOS keeps at most 64 pending notifications per app, so a daily summary
/// scales where one reminder per person would not. The schedule is rebuilt
/// whenever due dates change or the app opens, so as long as you open the
/// app at least once a month the reminders never run out.
nonisolated enum ReminderScheduler {
    private static let idPrefix = "checkin.daily."
    static let daysAhead = 30

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Works out each day's reminder from `(due date, name)` pairs.
    static func plan(
        dues: [(date: Date, name: String)],
        minutesAfterMidnight: Int,
        now: Date = .now
    ) -> [DailyReminder] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let sorted = dues.sorted { $0.date < $1.date }
        var reminders: [DailyReminder] = []
        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(byAdding: .minute, value: minutesAfterMidnight, to: day),
                  fire > now
            else { continue }
            let names = sorted.filter { $0.date <= fire }.map(\.name)
            if !names.isEmpty { reminders.append(DailyReminder(fireDate: fire, names: names)) }
        }
        return reminders
    }

    /// Replaces our pending notifications and updates the app badge.
    static func apply(_ reminders: [DailyReminder], enabled: Bool, dueNow: Int) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)

        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        try? await center.setBadgeCount(enabled ? dueNow : 0)
        guard enabled else { return }

        let calendar = Calendar.current
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = "Time to check in"
            content.body = body(for: reminder.names)
            content.sound = .default
            content.badge = NSNumber(value: reminder.names.count)

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let id = idPrefix + String(Int(reminder.fireDate.timeIntervalSince1970))
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func body(for names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return "Reach out to \(names[0])."
        case 2: return "Reach out to \(names[0]) and \(names[1])."
        case 3: return "\(names[0]), \(names[1]) and \(names[2]) are due for a check-in."
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) others are due for a check-in."
        }
    }
}
