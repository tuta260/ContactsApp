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
    var bucket: Bucket?

    init(snapshot: ContactSnapshot) {
        update(from: snapshot)
    }

    var status: TriageStatus {
        get { TriageStatus(rawValue: statusRaw) ?? .untriaged }
        set { statusRaw = newValue.rawValue }
    }

    var displayName: String {
        let full = [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ")
        if !full.isEmpty { return full }
        if !organization.isEmpty { return organization }
        return phoneNumbers.first ?? emails.first ?? "No name"
    }

    /// When this person is next due for a check-in, if they're tracked.
    var nextDueDate: Date? {
        guard status == .tracked, let bucket else { return nil }
        let anchor = lastContactedAt ?? triagedAt ?? .now
        return Calendar.current.date(byAdding: .day, value: bucket.cadenceDays, to: anchor)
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
    }

    func skip() {
        bucket = nil
        status = .skipped
        triagedAt = .now
    }

    func resetTriage() {
        bucket = nil
        status = .untriaged
        triagedAt = nil
    }
}
