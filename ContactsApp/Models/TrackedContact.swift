import Foundation
import SwiftData

enum TriageStatus: String {
    case untriaged
    case tracked
    case skipped
}

/// The app's copy of one person from the address book, plus how they were sorted.
@Model
final class TrackedContact {
    /// `CNContact.identifier` on the device that imported it. This differs
    /// between Mac and iPhone, so cross-device matching uses `matchKey`.
    var localIdentifier: String = ""
    /// Device-independent key: normalized phone, then email, then name.
    var matchKey: String = ""
    var givenName: String = ""
    var familyName: String = ""
    var organization: String = ""
    var phoneNumbers: [String] = []
    var emails: [String] = []
    /// Stored as a string (see `TriageStatus`) so it can be used in predicates.
    var statusRaw: String = TriageStatus.untriaged.rawValue
    var triagedAt: Date?
    var lastContactedAt: Date?
    /// First check-in date, spread across one cadence so sorting hundreds of
    /// people at once doesn't make them all due on the same day.
    var firstDueAt: Date?
    var snoozedUntil: Date?
    var bucket: Bucket?
    /// Custom reminders that name this person directly.
    var customReminders: [CustomReminder]? = []

    init(snapshot: ContactSnapshot) {
        update(from: snapshot)
    }

    var status: TriageStatus {
        get { TriageStatus(rawValue: statusRaw) ?? .untriaged }
        set { statusRaw = newValue.rawValue }
    }

    var hasPersonName: Bool {
        !givenName.trimmingCharacters(in: .whitespaces).isEmpty
            || !familyName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var displayName: String {
        let full = [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ")
        if !full.isEmpty { return full }
        if !organization.isEmpty { return organization }
        return phoneNumbers.first ?? emails.first ?? "No name"
    }

    /// When this person is next due for a check-in, if they're tracked.
    /// If you've written a reminder for them (or their whole bucket) that
    /// comes later than the check-in would, the check-in waits for that
    /// reminder instead, so you're only nudged once, with your note.
    var nextDueDate: Date? {
        guard let regular = regularDueDate else { return nil }
        return deferredTo == nil ? regular : nil
    }

    /// Open custom reminders that include this person, directly or through
    /// their bucket.
    var openCustomReminders: [CustomReminder] {
        let direct = customReminders ?? []
        let viaBucket = bucket?.customReminders ?? []
        return (direct + viaBucket).filter { !$0.isDone }
    }

    /// The reminder the regular check-in is waiting for: the soonest one you
    /// wrote that's on or after the date the check-in would have been.
    var deferredTo: CustomReminder? {
        guard let regular = regularDueDate else { return nil }
        return openCustomReminders
            .filter { $0.dueAt >= regular }
            .min { $0.dueAt < $1.dueAt }
    }

    /// The bucket-cadence check-in date, ignoring custom reminders.
    var regularDueDate: Date? {
        guard status == .tracked, let bucket, bucket.sendsReminders else { return nil }
        let calendar = Calendar.current
        let due: Date
        if let last = lastContactedAt {
            due = max(
                calendar.date(byAdding: .day, value: bucket.cadenceDays, to: last) ?? last,
                // Keeps the first round spread out even when old message
                // history says you're long overdue with lots of people.
                firstDueAt ?? .distantPast
            )
        } else if let firstDueAt {
            due = firstDueAt
        } else {
            let anchor = triagedAt ?? .now
            due = calendar.date(byAdding: .day, value: bucket.cadenceDays, to: anchor) ?? anchor
        }
        if let snoozedUntil, snoozedUntil > due { return snoozedUntil }
        return due
    }

    var isDue: Bool {
        guard let nextDueDate else { return false }
        return nextDueDate <= .now
    }

    /// A day between 1 and `cadence` days from now, derived from the match key
    /// so the same person lands on the same day on every device.
    static func spreadFirstDue(cadence: Int, key: String, from start: Date = .now) -> Date {
        var hash: UInt64 = 5381
        for byte in key.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        let offset = Int(hash % UInt64(max(cadence, 1))) + 1
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: start)
        return calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }

    func update(from snapshot: ContactSnapshot) {
        localIdentifier = snapshot.identifier
        matchKey = snapshot.matchKey
        givenName = snapshot.givenName
        familyName = snapshot.familyName
        organization = snapshot.organization
        phoneNumbers = snapshot.phoneNumbers
        emails = snapshot.emails
    }

    func assign(to bucket: Bucket) {
        self.bucket = bucket
        status = .tracked
        triagedAt = .now
        if lastContactedAt == nil {
            firstDueAt = Self.spreadFirstDue(cadence: bucket.cadenceDays, key: matchKey)
        }
        persist()
    }

    func skip() {
        bucket = nil
        status = .skipped
        triagedAt = .now
        firstDueAt = nil
        snoozedUntil = nil
        persist()
    }

    func resetTriage() {
        bucket = nil
        status = .untriaged
        triagedAt = nil
        firstDueAt = nil
        snoozedUntil = nil
        persist()
    }

    func markReachedOut() {
        lastContactedAt = .now
        snoozedUntil = nil
        persist()
    }

    /// Pushes the check-in to `days` days from today, at your reminder time.
    func snooze(days: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        snoozedUntil = calendar.date(byAdding: .day, value: days, to: today)
        persist()
    }

    /// Pushes the check-in to an exact date and time.
    func snooze(until date: Date) {
        snoozedUntil = date
        persist()
    }

    /// True when the next check-in comes from a snooze to a specific time
    /// (rather than a whole day), so the reminder fires at that time.
    var isSnoozedToExactTime: Bool {
        guard let snoozedUntil, nextDueDate == snoozedUntil else { return false }
        return snoozedUntil != Calendar.current.startOfDay(for: snoozedUntil)
    }

    /// Writes to disk immediately instead of waiting for autosave, so a
    /// force-quit (or Stop in Xcode) never loses a decision.
    private func persist() {
        try? modelContext?.save()
    }
}
