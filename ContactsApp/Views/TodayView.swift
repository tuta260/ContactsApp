import SwiftData
import SwiftUI
import UserNotifications

/// Who's due for a check-in now, and who's coming up this week.
struct TodayView: View {
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]

    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("notificationPermissionAsked") private var permissionAsked = false
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var messaging: TrackedContact?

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
            List {
                if remindersEnabled, notificationStatus == .notDetermined, !tracked.isEmpty {
                    Section {
                        reminderBanner
                    }
                }
                if !due.isEmpty {
                    Section("Reach out now") {
                        ForEach(due) { item in
                            DueRow(contact: item.contact, due: item.due) { messaging = item.contact }
                        }
                    }
                }
                if !upcoming.isEmpty {
                    Section("Coming up this week") {
                        ForEach(upcoming) { item in
                            DueRow(contact: item.contact, due: item.due) { messaging = item.contact }
                        }
                    }
                }
            }
            .overlay {
                if due.isEmpty && upcoming.isEmpty {
                    ContentUnavailableView(
                        "You're all caught up",
                        systemImage: "checkmark.circle",
                        description: Text(tracked.isEmpty
                            ? "Sort some contacts into buckets to start getting reminders."
                            : "Nobody's due this week.")
                    )
                }
            }
            .navigationTitle("Today")
        }
        .sheet(item: $messaging) { contact in
            MessageSheet(contact: contact)
        }
        .task(id: permissionAsked) {
            notificationStatus = await ReminderScheduler.authorizationStatus()
        }
        .onChange(of: AppRouter.shared.messageMatchKey, initial: true) { _, key in
            // A reminder's "Message" button asked to open this person.
            guard let key, let contact = tracked.first(where: { $0.matchKey == key }) else { return }
            messaging = contact
            AppRouter.shared.messageMatchKey = nil
        }
    }

    private var reminderBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.badge")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 6) {
                Text("Get a daily reminder").font(.headline)
                Text("One notification a day listing who's due. You can change the time in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Turn on reminders") {
                    Task {
                        _ = await ReminderScheduler.requestPermission()
                        permissionAsked = true
                        CheckInEngine.shared.scheduleReschedule()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DueRow: View {
    let contact: TrackedContact
    let due: Date
    let onMessage: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.displayName).font(.headline)
                if let bucket = contact.bucket {
                    Text("\(bucket.emoji) \(bucket.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(dueText)
                    .font(.caption)
                    .foregroundStyle(due <= .now ? .orange : .secondary)
                if let last = contact.lastContactedAt {
                    Text("Last reached out \(ReminderScheduler.elapsed(from: last, to: .now)) ago")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Message", action: onMessage)
                .buttonStyle(.borderedProminent)
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .contextMenu { actions }
        .swipeActions(edge: .trailing) {
            Button("Done", systemImage: "checkmark") { contact.markReachedOut() }
                .tint(.green)
            Button("Snooze", systemImage: "moon.zzz") { contact.snooze(days: 3) }
                .tint(.indigo)
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Reached out", systemImage: "checkmark.circle") { contact.markReachedOut() }
        Button("Push back a day", systemImage: "moon.zzz") { contact.snooze(days: 1) }
        Button("Snooze 3 days", systemImage: "moon.zzz") { contact.snooze(days: 3) }
        Button("Snooze 1 week", systemImage: "moon.zzz") { contact.snooze(days: 7) }
    }

    private var dueText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(due) { return "Due today" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: .now)).day ?? 0
        if days > 0 { return days == 1 ? "1 day overdue" : "\(days) days overdue" }
        return "Due " + due.formatted(.relative(presentation: .named))
    }
}
