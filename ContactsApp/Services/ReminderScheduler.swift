import Foundation
import UserNotifications

/// Everything a reminder needs to know about one person.
nonisolated struct ReminderItem: Sendable {
    let matchKey: String
    let name: String
    let bucketLabel: String
    let due: Date
    let lastContactedAt: Date?
}

nonisolated struct PlannedReminder: Sendable {
    let item: ReminderItem
    let fireDate: Date
}

/// One notification per person, at your reminder time on the day they're
/// due, with buttons to message them, push it back a day, or mark it done.
/// Anyone still overdue gets a fresh reminder at the next day's reminder time.
/// The system delivers these while the app is closed. macOS and iOS keep at
/// most 64 pending notifications per app, so only the soonest 60 are queued;
/// the schedule is rebuilt whenever anything changes, so the rest follow.
nonisolated enum ReminderScheduler {
    static let category = "CHECKIN"
    static let maxPending = 60
    static let daysAhead = 30
    private static let idPrefix = "checkin.person."

    enum Action {
        static let message = "MESSAGE"
        static let snooze = "SNOOZE_ONE_DAY"
        static let done = "ALREADY_REACHED_OUT"
    }

    static func registerActions() {
        let message = UNNotificationAction(identifier: Action.message, title: "Message", options: [.foreground])
        let snooze = UNNotificationAction(identifier: Action.snooze, title: "Push back a day", options: [])
        let done = UNNotificationAction(identifier: Action.done, title: "Already reached out", options: [])
        let category = UNNotificationCategory(
            identifier: category,
            actions: [message, snooze, done],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// The next reminder time strictly after `date`.
    static func nextSlot(after date: Date, minutesAfterMidnight: Int) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let slot = calendar.date(byAdding: .minute, value: minutesAfterMidnight, to: today) ?? date
        if slot > date { return slot }
        return calendar.date(byAdding: .day, value: 1, to: slot) ?? slot
    }

    /// Reminder time on the due day, or the next upcoming reminder time if
    /// that has already passed (so overdue people come up again tomorrow).
    static func fireDate(forDue due: Date, minutesAfterMidnight: Int, now: Date = .now) -> Date {
        let calendar = Calendar.current
        let dueDay = calendar.startOfDay(for: due)
        let onDueDay = calendar.date(byAdding: .minute, value: minutesAfterMidnight, to: dueDay) ?? due
        return onDueDay > now ? onDueDay : nextSlot(after: now, minutesAfterMidnight: minutesAfterMidnight)
    }

    static func plan(_ items: [ReminderItem], minutesAfterMidnight: Int, now: Date = .now) -> [PlannedReminder] {
        let horizon = Calendar.current.date(byAdding: .day, value: daysAhead, to: now) ?? now
        return items
            .map { PlannedReminder(item: $0, fireDate: fireDate(forDue: $0.due, minutesAfterMidnight: minutesAfterMidnight, now: now)) }
            .filter { $0.fireDate <= horizon }
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(maxPending)
            .map { $0 }
    }

    /// Replaces our pending reminders, clears delivered ones for people who
    /// are no longer due, and sets the Dock badge to how many are due now.
    static func apply(_ plan: [PlannedReminder], enabled: Bool, stillDue: Set<String>) async {
        let center = UNUserNotificationCenter.current()

        let pending = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.hasPrefix(idPrefix) })

        let delivered = await center.deliveredNotifications()
        let stale = delivered.compactMap { notification -> String? in
            let id = notification.request.identifier
            guard id.hasPrefix(idPrefix) else { return nil }
            let key = notification.request.content.userInfo["matchKey"] as? String
            return (enabled && key.map(stillDue.contains) == true) ? nil : id
        }
        center.removeDeliveredNotifications(withIdentifiers: stale)

        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        try? await center.setBadgeCount(enabled ? stillDue.count : 0)
        guard enabled else { return }

        let calendar = Calendar.current
        for reminder in plan {
            let item = reminder.item
            let content = UNMutableNotificationContent()
            content.title = "Check in with \(item.name)"
            content.body = body(for: item, at: reminder.fireDate)
            content.sound = .default
            content.categoryIdentifier = category
            content.threadIdentifier = "checkin"
            content.userInfo = ["matchKey": item.matchKey]

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            // Includes the day so a reminder already delivered today isn't
            // replaced when tomorrow's is queued.
            let day = calendar.dateComponents([.year, .month, .day], from: reminder.fireDate)
            let id = "\(idPrefix)\(item.matchKey).\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func body(for item: ReminderItem, at fireDate: Date) -> String {
        guard let last = item.lastContactedAt else {
            return "Time for a first check-in · \(item.bucketLabel)"
        }
        return "It's been \(elapsed(from: last, to: fireDate)) since you last reached out · \(item.bucketLabel)"
    }

    /// "3 days", "2 weeks", "4 months".
    static func elapsed(from start: Date, to end: Date) -> String {
        let calendar = Calendar.current
        let days = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 1)
        func unit(_ count: Int, _ name: String) -> String { "\(count) \(name)\(count == 1 ? "" : "s")" }
        if days < 14 { return unit(days, "day") }
        if days < 60 { return unit(days / 7, "week") }
        return unit(days / 30, "month")
    }
}
