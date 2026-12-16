import Foundation
import SwiftData

enum DefaultBuckets {
    private struct Seed {
        let emoji: String
        let name: String
        let cadenceDays: Int
        let template: String
        let keywords: [String]
        var sendsReminders = true
    }

    /// Cadences start from how often each group realistically needs a
    /// nudge; tweak any of them in the Buckets tab.
    /// Voice keywords are chosen so they don't collide: when two match, the
    /// phrase said last (and then the longer one) wins, so "best friend from
    /// home" picks home and "stanford professor" picks the professor bucket.
    private static let seeds: [Seed] = [
        Seed(emoji: "🫶", name: "Very close friends at Stanford", cadenceDays: 10,
             template: "yo {firstName}! free this week?",
             keywords: ["best friend", "closest", "very close stanford", "inner circle"]),
        Seed(emoji: "🏡", name: "Very close friends from home", cadenceDays: 14,
             template: "hey {firstName}! miss you, how's everything at home?",
             keywords: ["home", "best friend from home", "very close home", "hometown"]),
        Seed(emoji: "🌲", name: "Close friends at Stanford", cadenceDays: 21,
             template: "hey {firstName}! we should get a meal soon, free this week?",
             keywords: ["close", "close friend", "good friend", "stanford friend"]),
        Seed(emoji: "👋", name: "People I know at Stanford", cadenceDays: 45,
             template: "hey {firstName}! been a minute, how's your quarter going?",
             keywords: ["stanford", "know", "acquaintance", "campus"]),
        Seed(emoji: "🎒", name: "Friends at other colleges", cadenceDays: 30,
             template: "hey {firstName}! how's school going?",
             keywords: ["other college", "other school", "college"]),
        Seed(emoji: "🔕", name: "No reminders", cadenceDays: 90,
             template: "hey {firstName}!",
             keywords: ["no reminder", "no reminders", "don't remind", "never", "ignore"],
             sendsReminders: false),
        Seed(emoji: "🧭", name: "Professors & mentors from home", cadenceDays: 60,
             template: "Hi {firstName}, hope you're doing well! Wanted to share a quick update on how things are going at Stanford.",
             keywords: ["professor from home", "mentor from home", "teacher", "coach"]),
        Seed(emoji: "🎓", name: "Professors & mentors at Stanford", cadenceDays: 45,
             template: "Hi {firstName}, hope your quarter is going well! Would you have time to catch up soon?",
             keywords: ["professor", "prof", "mentor", "advisor", "stanford professor", "stanford mentor"]),
        Seed(emoji: "💼", name: "VCs", cadenceDays: 60,
             template: "Hi {firstName}, wanted to share a quick update on what I'm building.",
             keywords: ["vc", "investor", "venture"]),
        Seed(emoji: "🏛️", name: "Senior people outside Stanford", cadenceDays: 75,
             template: "Hi {firstName}, hope all is well! Wanted to share a quick update and see how you're doing.",
             keywords: ["senior", "executive", "boss", "manager", "outside"]),
    ]

    /// Starter bucket names unique to earlier versions of the app.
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
        guard existing.isEmpty || !legacy.isEmpty else { return }

        for (index, seed) in seeds.enumerated() where !keptNames.contains(seed.name) {
            context.insert(Bucket(
                name: seed.name,
                emoji: seed.emoji,
                cadenceDays: seed.cadenceDays,
                messageTemplate: seed.template,
                sortOrder: index,
                keywords: seed.keywords,
                sendsReminders: seed.sendsReminders
            ))
        }
        try? context.save()
    }
}
