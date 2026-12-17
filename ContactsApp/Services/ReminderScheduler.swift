import Foundation
import UserNotifications

nonisolated enum ReminderKind: String, Sendable {
    /// A regular check-in from someone's bucket cadence.
    case person
    /// A reminder you wrote yourself.
    case custom
}

/// Everything a notification needs to know.
nonisolated struct ReminderItem: Sendable {
    let kind: ReminderKind
    /// Contact match key, or the custom reminder's UUID.
    let key: String
    /// Person's first name, or the custom reminder's note.
    let name: String
    /// Bucket label, or who the custom reminder is for.
    let detail: String
    let lastContactedAt: Date?
    let due: Date
    /// Fire at `due` itself rather than at the daily reminder time.
    let exactTime: Bool
    /// For a custom reminder about one person: shown like a regular
    /// check-in for them, with this note added.
    var note: String? = nil

    var id: String { "\(kind.rawValue).\(key)" }
}

nonisolated struct PlannedReminder: Sendable {
    let item: ReminderItem
    let fireDate: Date
}

/// Schedules one notification per due check-in or custom reminder. The
/// system delivers them while the app is closed. Anything still overdue
/// comes up again at the next day's reminder time. macOS keeps at most 64
/// pending notifications per app, so only the soonest 60 are queued; the
/// schedule is rebuilt whenever anything changes, so the rest follow.
nonisolated enum ReminderScheduler {
    static let maxPending = 60
    static let daysAhead = 30
    private static let idPrefix = "checkin."

    enum Category {
        static let person = "CHECKIN"
        static let custom = "CUSTOM"
        /// A custom reminder about one person: same buttons as a check-in.
        static let customPerson = "CUSTOM_PERSON"
    }

    /// Notification buttons. macOS shows them in the notification's
    /// Options drop-down.
    enum Action {
        static let message = "MESSAGE"
        static let done = "DONE"
        static let tomorrow = "SNOOZE_1"
        static let threeDays = "SNOOZE_3"
        static let nextWeek = "SNOOZE_7"
        static let pickDate = "PICK_DATE"

        static func snoozeDays(_ action: String) -> Int? {
            switch action {
            case tomorrow: 1
            case threeDays: 3
            case nextWeek: 7
            default: nil
            }
        }
    }

    static func registerActions() {
        let tomorrow = UNNotificationAction(identifier: Action.tomorrow, title: "Remind me tomorrow", options: [])
        let threeDays = UNNotificationAction(identifier: Action.threeDays, title: "Remind me in 3 days", options: [])
        let nextWeek = UNNotificationAction(identifier: Action.nextWeek, title: "Remind me next week", options: [])
        let pick = UNNotificationAction(identifier: Action.pickDate, title: "Pick a date…", options: [.foreground])

        let personActions = [
            UNNotificationAction(identifier: Action.message, title: "Open in Messages", options: [.foreground]),
            UNNotificationAction(identifier: Action.done, title: "Already reached out", options: []),
            tomorrow, threeDays, nextWeek, pick,
        ]
        let person = UNNotificationCategory(
            identifier: Category.person, actions: personActions, intentIdentifiers: [], options: []
        )
        let customPerson = UNNotificationCategory(
            identifier: Category.customPerson, actions: personActions, intentIdentifiers: [], options: []
        )
        let custom = UNNotificationCategory(
            identifier: Category.custom,
            actions: [
                UNNotificationAction(identifier: Action.done, title: "Done", options: []),
                tomorrow, threeDays, nextWeek, pick,
            ],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([person, custom, customPerson])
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

    /// Exact-time items fire at their time; others at the reminder time on
    /// the due day. Anything already past comes up at the next reminder time.
    static func fireDate(for item: ReminderItem, minutesAfterMidnight: Int, now: Date = .now) -> Date {
        let calendar = Calendar.current
        let target = item.exactTime
            ? item.due
            : calendar.date(byAdding: .minute, value: minutesAfterMidnight, to: calendar.startOfDay(for: item.due)) ?? item.due
        return target > now ? target : nextSlot(after: now, minutesAfterMidnight: minutesAfterMidnight)
    }

    static func plan(_ items: [ReminderItem], minutesAfterMidnight: Int, now: Date = .now) -> [PlannedReminder] {
        let horizon = Calendar.current.date(byAdding: .day, value: daysAhead, to: now) ?? now
        return items
            .map { PlannedReminder(item: $0, fireDate: fireDate(for: $0, minutesAfterMidnight: minutesAfterMidnight, now: now)) }
            .filter { $0.fireDate <= horizon }
            .sorted { ($0.fireDate, $0.item.kind == .custom ? 0 : 1) < ($1.fireDate, $1.item.kind == .custom ? 0 : 1) }
            .prefix(maxPending)
            .map { $0 }
    }

    /// Replaces our pending notifications, clears delivered ones that are no
    /// longer due, and sets the Dock badge.
    static func apply(_ plan: [PlannedReminder], enabled: Bool, stillDue: Set<String>) async {
        let center = UNUserNotificationCenter.current()

        let pending = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.hasPrefix(idPrefix) })

        let delivered = await center.deliveredNotifications()
        let stale = delivered.compactMap { notification -> String? in
            let id = notification.request.identifier
            guard id.hasPrefix(idPrefix) else { return nil }
            let info = notification.request.content.userInfo
            let itemID = "\(info["kind"] as? String ?? "").\(info["key"] as? String ?? "")"
            return (enabled && stillDue.contains(itemID)) ? nil : id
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
            switch item.kind {
            case .person:
                content.title = "Check in with \(item.name)"
                content.body = personBody(for: item, at: reminder.fireDate)
                content.categoryIdentifier = Category.person
            case .custom:
                if let note = item.note {
                    // About one person: a regular check-in, plus what to do.
                    content.title = "Check in with \(item.name)"
                    content.body = "\(note)\n\(personBody(for: item, at: reminder.fireDate))"
                    content.categoryIdentifier = Category.customPerson
                } else {
                    content.title = item.name
                    content.body = "Reach out to \(item.detail)"
                    content.categoryIdentifier = Category.custom
                }
            }
            content.sound = .default
            content.threadIdentifier = "checkin"
            content.userInfo = ["kind": item.kind.rawValue, "key": item.key]

            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            // Includes the time so one already delivered today isn't
            // replaced when the next one is queued.
            let stamp = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)-\(parts.hour ?? 0)-\(parts.minute ?? 0)"
            let request = UNNotificationRequest(identifier: "\(idPrefix)\(item.id).\(stamp)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    static func personBody(for item: ReminderItem, at fireDate: Date) -> String {
        guard let last = item.lastContactedAt else {
            return "Time for a first check-in · \(item.detail)"
        }
        return "It's been \(elapsed(from: last, to: fireDate)) since you last reached out · \(item.detail)"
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
