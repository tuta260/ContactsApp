import SwiftData
import SwiftUI

/// Who's due for a check-in now, and who's coming up this week.
struct TodayView: View {
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]

    private struct DueItem: Identifiable {
        let contact: TrackedContact
        let due: Date
        var id: PersistentIdentifier { contact.persistentModelID }
    }

    private var items: [DueItem] {
        tracked
            .compactMap { c in c.nextDueDate.map { DueItem(contact: c, due: $0) } }
            .sorted { $0.due < $1.due }
    }

    var body: some View {
        let now = Date.now
        let weekOut = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let due = items.filter { $0.due <= now }
        let upcoming = items.filter { $0.due > now && $0.due <= weekOut }

        NavigationStack {
            Group {
                if due.isEmpty && upcoming.isEmpty {
                    ContentUnavailableView(
                        "You're all caught up",
                        systemImage: "checkmark.circle",
                        description: Text(tracked.isEmpty
                            ? "Sort some contacts into buckets to start getting reminders."
                            : "Nobody's due this week.")
                    )
                } else {
                    List {
                        if !due.isEmpty {
                            Section("Reach out now") {
                                ForEach(due) { DueRow(contact: $0.contact, due: $0.due) }
                            }
                        }
                        if !upcoming.isEmpty {
                            Section("Coming up this week") {
                                ForEach(upcoming) { DueRow(contact: $0.contact, due: $0.due) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Today")
        }
    }
}

private struct DueRow: View {
    let contact: TrackedContact
    let due: Date

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.displayName).font(.headline)
                if let bucket = contact.bucket {
                    Text("\(bucket.emoji) \(bucket.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(due, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(due <= .now ? .orange : .secondary)
            }
            Spacer()
            Button("Reached out") {
                contact.lastContactedAt = .now
            }
            .buttonStyle(.bordered)
        }
    }
}
