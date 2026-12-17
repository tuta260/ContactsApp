import SwiftData
import SwiftUI

/// Reminders you write yourself: who to reach out to, when, and about what.
struct RemindersView: View {
    @Query(sort: \CustomReminder.dueAt) private var reminders: [CustomReminder]
    @State private var editing: CustomReminder?
    @State private var creating = false

    private var open: [CustomReminder] { reminders.filter { !$0.isDone } }
    private var done: [CustomReminder] {
        reminders
            .filter(\.isDone)
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !open.isEmpty {
                    Section("Upcoming") {
                        ForEach(open) { reminder in
                            CustomReminderRow(reminder: reminder) { editing = reminder }
                        }
                    }
                }
                if !done.isEmpty {
                    Section("Done") {
                        ForEach(done.prefix(20)) { reminder in
                            CustomReminderRow(reminder: reminder) { editing = reminder }
                        }
                    }
                }
            }
            .overlay {
                if reminders.isEmpty {
                    ContentUnavailableView {
                        Label("No reminders yet", systemImage: "note.text")
                    } description: {
                        Text("Write a note to reach out to someone, a few people, or a whole bucket on a specific date.")
                    } actions: {
                        Button("New reminder") { creating = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Reminders")
            .toolbar {
                ToolbarItem {
                    Button("New reminder", systemImage: "plus") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) { ReminderEditorSheet() }
        .sheet(item: $editing) { ReminderEditorSheet(reminder: $0) }
    }
}

/// One custom reminder in a list, with Done and push-back actions.
struct CustomReminderRow: View {
    @Environment(\.modelContext) private var context
    let reminder: CustomReminder
    let onEdit: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(reminder.title)
                    .font(.headline)
                    .strikethrough(reminder.isDone)
                Text(reminder.audienceDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(reminder.dueAt, format: .dateTime.weekday(.abbreviated).month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(reminder.isOverdue ? .orange : .secondary)
            }
            Spacer()
            if reminder.isDone {
                Button("Reopen") { reminder.reopen() }
                    .buttonStyle(.bordered)
            } else {
                Button("Done") { reminder.complete() }
                    .buttonStyle(.borderedProminent)
            }
            Menu {
                Button("Edit", systemImage: "pencil", action: onEdit)
                if !reminder.isDone {
                    Button("Push back a day", systemImage: "moon.zzz") { reminder.snooze(days: 1) }
                    Button("Push back a week", systemImage: "moon.zzz") { reminder.snooze(days: 7) }
                }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) {
                    context.delete(reminder)
                    try? context.save()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onEdit)
    }
}

/// Create or edit a custom reminder: a note, a date and time, and who it's
/// for (any mix of individual people and whole buckets).
struct ReminderEditorSheet: View {
    var reminder: CustomReminder?
    /// People to pre-fill when creating from someone's row.
    var initialPeople: [TrackedContact] = []

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\TrackedContact.givenName), SortDescriptor(\TrackedContact.familyName)])
    private var allContacts: [TrackedContact]
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]

    @State private var note = ""
    @State private var dueAt = ReminderEditorSheet.defaultDate(daysAhead: 14)
    @State private var people: [TrackedContact] = []
    @State private var pickedBuckets: [Bucket] = []
    @State private var search = ""
    @State private var loaded = false

    private var canSave: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !people.isEmpty || !pickedBuckets.isEmpty
    }

    private var searchResults: [TrackedContact] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        return allContacts
            .filter { $0.displayName.localizedCaseInsensitiveContains(query) && !people.contains($0) }
            .prefix(8)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What to reach out about") {
                    TextField("e.g. Ask how the internship search is going", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                Section("When") {
                    DatePicker("Date and time", selection: $dueAt, displayedComponents: [.date, .hourAndMinute])
                    HStack {
                        ForEach([(7, "1 week"), (14, "2 weeks"), (21, "3 weeks"), (30, "1 month")], id: \.0) { days, label in
                            Button(label) { dueAt = Self.defaultDate(daysAhead: days) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }

                Section {
                    ForEach(people) { person in
                        HStack {
                            Text(person.displayName)
                            if let bucket = person.bucket {
                                Text(bucket.emoji).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove", systemImage: "minus.circle.fill") {
                                people.removeAll { $0 == person }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                    }
                    TextField("Add a person…", text: $search)
                    ForEach(searchResults) { person in
                        Button {
                            people.append(person)
                            search = ""
                        } label: {
                            Label(person.displayName, systemImage: "plus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    Text("People")
                }

                Section {
                    ForEach(buckets) { bucket in
                        Toggle(bucket.label, isOn: Binding(
                            get: { pickedBuckets.contains(bucket) },
                            set: { on in
                                if on { pickedBuckets.append(bucket) } else { pickedBuckets.removeAll { $0 == bucket } }
                            }
                        ))
                    }
                } header: {
                    Text("Whole buckets")
                } footer: {
                    Text("Picks everyone in the bucket, including people added to it later.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(reminder == nil ? "New reminder" : "Edit reminder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 600)
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let reminder {
            note = reminder.note
            dueAt = reminder.dueAt
            people = reminder.sortedPeople
            pickedBuckets = reminder.sortedBuckets
        } else {
            people = initialPeople
        }
    }

    private func save() {
        if let reminder {
            reminder.note = note
            reminder.dueAt = dueAt
            reminder.people = people
            reminder.buckets = pickedBuckets
        } else {
            context.insert(CustomReminder(note: note, dueAt: dueAt, people: people, buckets: pickedBuckets))
        }
        try? context.save()
        dismiss()
    }

    /// `daysAhead` days from today at your usual reminder time.
    static func defaultDate(daysAhead: Int) -> Date {
        let minutes = UserDefaults.standard.object(forKey: "reminderMinutes") as? Int ?? 600
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: daysAhead, to: calendar.startOfDay(for: .now)) ?? .now
        return calendar.date(byAdding: .minute, value: minutes, to: day) ?? day
    }
}
