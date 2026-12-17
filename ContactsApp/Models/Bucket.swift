import Foundation
import SwiftData

/// A group of people who share a check-in cadence.
/// All properties have defaults and there are no unique constraints so the
/// store can be synced with CloudKit later without a migration.
@Model
final class Bucket {
    var name: String = ""
    var emoji: String = ""
    /// How many days between check-ins.
    var cadenceDays: Int = 14
    var sortOrder: Int = 0
    /// Off for people you want to keep track of but never be nudged about.
    var sendsReminders: Bool = true

    // No longer used by the app (message templates and voice sorting were
    // removed). Kept so existing saved data opens without a migration.
    var messageTemplate: String = ""
    var keywords: [String] = []

    @Relationship(deleteRule: .nullify, inverse: \TrackedContact.bucket)
    var contacts: [TrackedContact]? = []

    /// Custom reminders aimed at everyone in this bucket.
    var customReminders: [CustomReminder]? = []

    init(
        name: String,
        emoji: String,
        cadenceDays: Int,
        sortOrder: Int,
        sendsReminders: Bool = true
    ) {
        self.name = name
        self.emoji = emoji
        self.cadenceDays = cadenceDays
        self.sortOrder = sortOrder
        self.sendsReminders = sendsReminders
    }

    var label: String { "\(emoji) \(name)" }

    var cadenceDescription: String {
        sendsReminders ? "Every \(cadenceDays) days" : "No reminders"
    }

    var trackedCount: Int {
        (contacts ?? []).filter { $0.status == .tracked }.count
    }
}
