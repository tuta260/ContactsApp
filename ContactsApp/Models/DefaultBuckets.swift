import Foundation
import SwiftData

enum DefaultBuckets {
    private struct Seed {
        let emoji: String
        let name: String
        let cadenceDays: Int
        let template: String
        let keywords: [String]
    }

    private static let seeds: [Seed] = [
        Seed(emoji: "🫶", name: "Close friends", cadenceDays: 14,
             template: "yo {firstName}! free this week?",
             keywords: ["close", "close friend", "best friend", "tight"]),
        Seed(emoji: "🎒", name: "High school & other colleges", cadenceDays: 21,
             template: "hey {firstName}! been a minute, how's everything going?",
             keywords: ["high school", "home", "hometown", "other college"]),
        Seed(emoji: "🌲", name: "Stanford", cadenceDays: 42,
             template: "hey {firstName}! we should grab a meal soon, free next week?",
             keywords: ["stanford", "campus", "acquaintance"]),
        Seed(emoji: "🎓", name: "Professors & mentors", cadenceDays: 60,
             template: "Hi {firstName}, hope you're doing well! Wanted to share a quick update on what I've been up to.",
             keywords: ["professor", "prof", "mentor", "teacher"]),
        Seed(emoji: "💼", name: "VCs", cadenceDays: 75,
             template: "Hi {firstName}, wanted to share a quick update on what I'm building.",
             keywords: ["vc", "investor", "venture"]),
        Seed(emoji: "🏡", name: "Family", cadenceDays: 30,
             template: "Hi {firstName}! Just checking in, how are you?",
             keywords: ["family", "uncle", "aunt", "auntie", "cousin"]),
    ]

    /// Inserts the starter buckets the first time the app runs.
    static func seedIfNeeded(in context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<Bucket>())) ?? 0
        guard existing == 0 else { return }
        for (index, seed) in seeds.enumerated() {
            context.insert(Bucket(
                name: seed.name,
                emoji: seed.emoji,
                cadenceDays: seed.cadenceDays,
                messageTemplate: seed.template,
                sortOrder: index,
                keywords: seed.keywords
            ))
        }
        try? context.save()
    }
}
