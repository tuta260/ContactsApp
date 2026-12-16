import Foundation
import SwiftData

/// A group of people who share a check-in cadence and message template.
/// All properties have defaults and there are no unique constraints so the
/// store can be synced with CloudKit later without a migration.
@Model
final class Bucket {
    var name: String = ""
    var emoji: String = ""
    /// How many days between check-ins.
    var cadenceDays: Int = 14
    /// Message suggested when reaching out. `{firstName}` is substituted.
    var messageTemplate: String = ""
    var sortOrder: Int = 0
    /// Spoken words that select this bucket during voice sorting.
    var keywords: [String] = []
    /// Off for people you want to keep track of but never be nudged about.
    var sendsReminders: Bool = true

    @Relationship(deleteRule: .nullify, inverse: \TrackedContact.bucket)
    var contacts: [TrackedContact]? = []

    init(
        name: String,
        emoji: String,
        cadenceDays: Int,
        messageTemplate: String,
        sortOrder: Int,
        keywords: [String],
        sendsReminders: Bool = true
    ) {
        self.name = name
        self.emoji = emoji
        self.cadenceDays = cadenceDays
        self.messageTemplate = messageTemplate
        self.sortOrder = sortOrder
        self.keywords = keywords
        self.sendsReminders = sendsReminders
    }

    var cadenceDescription: String {
        sendsReminders ? "Every \(cadenceDays) days" : "No reminders"
    }

    var trackedCount: Int {
        (contacts ?? []).filter { $0.status == .tracked }.count
    }

    func message(for contact: TrackedContact) -> String {
        let first = contact.givenName.isEmpty ? contact.displayName : contact.givenName
        return messageTemplate.replacingOccurrences(of: "{firstName}", with: first)
    }
}
