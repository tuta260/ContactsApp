import SwiftData
import SwiftUI
import UserNotifications

/// Your reminders and check-ins that are due now or coming up this week.
struct TodayView: View {
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]
    @Query(filter: #Predicate<CustomReminder> { !$0.isDone }, sort: \CustomReminder.dueAt)
    private var openReminders: [CustomReminder]

    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("notificationPermissionAsked") private var permissionAsked = false
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var editingReminder: CustomReminder?
    @State private var newReminderFor: TrackedContact?

    private struct DueItem: Identifiable {
        let contact: TrackedContact
        let due: Date
        var id: PersistentIdentifier { contact.persistentModelID }
    }

    var body: some View {
        let now = Date.now
        let weekOut = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let items = tracked
            .compactMap { c in c.nextDueDate.map { DueItem(contact: c, due: $0) } }
            .sorted { $0.due < $1.due }
        let due = items.filter { $0.due <= now }
        let upcoming = items.filter { $0.due > now && $0.due <= weekOut }
        let reminders = openReminders.filter { $0.dueAt <= weekOut }
        let isEmpty = due.isEmpty && upcoming.isEmpty && reminders.isEmpty

        NavigationStack {
            List {
                if remindersEnabled, notificationStatus == .notDetermined, !tracked.isEmpty {
                    Section { reminderBanner }
                }
                if !reminders.isEmpty {
                    Section("Your reminders") {
                        ForEach(reminders) { reminder in
                            CustomReminderRow(reminder: reminder) { editingReminder = reminder }
                        }
                    }
                }
                if !due.isEmpty {
                    Section("Reach out now") {
                        ForEach(due) { item in
                            DueRow(contact: item.contact, due: item.due) { newReminderFor = item.contact }
                        }
                    }
                }
                if !upcoming.isEmpty {
                    Section("Coming up this week") {
                        ForEach(upcoming) { item in
                            DueRow(contact: item.contact, due: item.due) { newReminderFor = item.contact }
                        }
                    }
                }
            }
            .overlay {
                if isEmpty {
                    ContentUnavailableView(
                        "You're all caught up",
                        systemImage: "checkmark.circle",
                        description: Text("Nobody's due this week.")
                    )
                }
            }
            .navigationTitle("Today")
        }
        .sheet(item: $editingReminder) { ReminderEditorSheet(reminder: $0) }
        .sheet(item: $newReminderFor) { ReminderEditorSheet(initialPeople: [$0]) }
        .task(id: permissionAsked) {
            notificationStatus = await ReminderScheduler.authorizationStatus()
        }
    }

    private var reminderBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.badge")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn on reminders").font(.headline)
                Text("Get a notification when someone's due, with options to push it back.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Allow notifications") {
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
    let onAddReminder: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.displayName).font(.headline)
                if let bucket = contact.bucket {
                    Text(bucket.label)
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
            Button("Message") {
                SystemLinks.openConversation(phones: contact.phoneNumbers, emails: contact.emails)
            }
            .buttonStyle(.bordered)
            Button("Done") { contact.markReachedOut() }
                .buttonStyle(.borderedProminent)
            Menu {
                Button("Push back a day", systemImage: "moon.zzz") { contact.snooze(days: 1) }
                Button("Push back 3 days", systemImage: "moon.zzz") { contact.snooze(days: 3) }
                Button("Push back a week", systemImage: "moon.zzz") { contact.snooze(days: 7) }
                Button("Pick a date…", systemImage: "calendar") {
                    AppRouter.shared.snoozeTarget = .person(contact.matchKey)
                }
                Divider()
                Button("Add a reminder…", systemImage: "note.text.badge.plus", action: onAddReminder)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var dueText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(due) { return "Due today" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: .now)).day ?? 0
        if days > 0 { return days == 1 ? "1 day overdue" : "\(days) days overdue" }
        return "Due " + due.formatted(.relative(presentation: .named))
    }
}
