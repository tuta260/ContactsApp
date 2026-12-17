import Foundation
import SwiftData

/// A one-off reminder you write yourself: reach out to these people (and/or
/// everyone in these buckets) on this date, about this.
@Model
final class CustomReminder {
    /// Stable ID used in notification identifiers.
    var id: UUID = UUID()
    /// What to reach out about.
    var note: String = ""
    var dueAt: Date = Date.now
    var isDone: Bool = false
    var completedAt: Date?
    var createdAt: Date = Date.now

    @Relationship(deleteRule: .nullify, inverse: \TrackedContact.customReminders)
    var people: [TrackedContact]? = []

    @Relationship(deleteRule: .nullify, inverse: \Bucket.customReminders)
    var buckets: [Bucket]? = []

    init(note: String, dueAt: Date, people: [TrackedContact], buckets: [Bucket]) {
        self.note = note
        self.dueAt = dueAt
        self.people = people
        self.buckets = buckets
    }

    var isOverdue: Bool { !isDone && dueAt <= .now }

    var sortedPeople: [TrackedContact] {
        (people ?? []).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    var sortedBuckets: [Bucket] {
        (buckets ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    /// "Priya, Alex and 2 others · everyone in 💼 VCs"
    var audienceDescription: String {
        var parts: [String] = []
        let names = sortedPeople.map(\.displayName)
        switch names.count {
        case 0: break
        case 1: parts.append(names[0])
        case 2: parts.append("\(names[0]) and \(names[1])")
        case 3: parts.append("\(names[0]), \(names[1]) and \(names[2])")
        default: parts.append("\(names[0]), \(names[1]) and \(names.count - 2) others")
        }
        parts += sortedBuckets.map { "everyone in \($0.label)" }
        return parts.isEmpty ? "No one picked" : parts.joined(separator: " · ")
    }

    /// The title shown in lists and notifications.
    var title: String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Reach out" : trimmed
    }

    /// Everyone this reminder covers: people picked individually plus
    /// everyone currently tracked in the picked buckets.
    var coveredPeople: [TrackedContact] {
        var seen = Set<PersistentIdentifier>()
        let all = (people ?? []) + (buckets ?? []).flatMap { $0.contacts ?? [] }
        return all.filter { $0.status == .tracked && seen.insert($0.persistentModelID).inserted }
    }

    /// The single person this reminder is about, if it names exactly one
    /// person and no buckets. Its notification then looks like a regular
    /// check-in for them, plus the note.
    var singlePerson: TrackedContact? {
        guard (buckets ?? []).isEmpty, let people, people.count == 1 else { return nil }
        return people.first
    }

    /// Marks it done. Everyone it covers counts as reached out, so their
    /// regular check-ins restart from today.
    func complete() {
        isDone = true
        completedAt = .now
        for person in coveredPeople {
            person.lastContactedAt = .now
            person.snoozedUntil = nil
        }
        persist()
    }

    func reopen() {
        isDone = false
        completedAt = nil
        persist()
    }

    /// Moves it `days` days from today, keeping its time of day.
    func snooze(days: Int) {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: dueAt)
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: .now)) ?? .now
        dueAt = calendar.date(bySettingHour: time.hour ?? 10, minute: time.minute ?? 0, second: 0, of: day) ?? day
        persist()
    }

    func snooze(until date: Date) {
        dueAt = date
        persist()
    }

    private func persist() {
        try? modelContext?.save()
    }
}
