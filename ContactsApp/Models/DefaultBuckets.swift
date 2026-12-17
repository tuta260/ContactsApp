import Foundation
import SwiftData

enum DefaultBuckets {
    private struct Seed {
        let emoji: String
        let name: String
        let cadenceDays: Int
        var sendsReminders = true
    }

    private static let veryCloseStanford = "Very close friends at Stanford"

    /// Cadences start from how often each group realistically needs a
    /// nudge; tweak any of them in the Buckets tab.
    private static let seeds: [Seed] = [
        Seed(emoji: "🫶", name: veryCloseStanford, cadenceDays: 10, sendsReminders: false),
        Seed(emoji: "🏡", name: "Very close friends from home", cadenceDays: 14),
        Seed(emoji: "🌲", name: "Close friends at Stanford", cadenceDays: 21),
        Seed(emoji: "👋", name: "People I know at Stanford", cadenceDays: 45),
        Seed(emoji: "🎒", name: "Friends at other colleges", cadenceDays: 30),
        Seed(emoji: "🔕", name: "No reminders", cadenceDays: 90, sendsReminders: false),
        Seed(emoji: "🧭", name: "Professors & mentors from home", cadenceDays: 60),
        Seed(emoji: "🎓", name: "Professors & mentors at Stanford", cadenceDays: 45),
        Seed(emoji: "💼", name: "VCs", cadenceDays: 60),
        Seed(emoji: "🏛️", name: "Senior people outside Stanford", cadenceDays: 75),
    ]

    /// Starter bucket names unique to the first version of the app.
    private static let legacyOnlyNames: Set<String> = [
        "Close friends", "High school & other colleges", "Stanford",
        "Professors & mentors", "Family",
    ]

    /// First launch: insert the buckets. After an update from the old
    /// starter set: swap it for the current one. People in a removed bucket
    /// go back to the sorting queue; skipped people are untouched. Once the
    /// old names are gone this never runs again, so your edits are safe.
    static func seedIfNeeded(in context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Bucket>())) ?? []

        let hasLegacySet = existing.contains { legacyOnlyNames.contains($0.name) }
        // The old set also had a "VCs" bucket; it's replaced along with the rest.
        let legacy = hasLegacySet
            ? existing.filter { legacyOnlyNames.contains($0.name) || $0.name == "VCs" }
            : []
        for bucket in legacy {
            for contact in bucket.contacts ?? [] { contact.resetTriage() }
            context.delete(bucket)
        }

        let keptNames = Set(existing.filter { !legacy.contains($0) }.map(\.name))
        if existing.isEmpty || !legacy.isEmpty {
            for (index, seed) in seeds.enumerated() where !keptNames.contains(seed.name) {
                context.insert(Bucket(
                    name: seed.name,
                    emoji: seed.emoji,
                    cadenceDays: seed.cadenceDays,
                    sortOrder: index,
                    sendsReminders: seed.sendsReminders
                ))
            }
        }

        applyOneTimeChanges(to: existing.filter { !legacy.contains($0) })
        try? context.save()
    }

    /// Changes to buckets you already have, applied once each so they never
    /// undo an edit you make afterwards.
    private static func applyOneTimeChanges(to buckets: [Bucket]) {
        let defaults = UserDefaults.standard
        let key = "oneTime.veryCloseStanfordNoReminders"
        if !defaults.bool(forKey: key) {
            buckets.first { $0.name == veryCloseStanford }?.sendsReminders = false
            defaults.set(true, forKey: key)
        }
    }
}
