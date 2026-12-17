import SwiftData
import SwiftUI

struct BucketsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "skipped" })
    private var skipped: [TrackedContact]
    @State private var showingNewBucket = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(buckets) { bucket in
                        NavigationLink {
                            BucketEditor(bucket: bucket)
                        } label: {
                            BucketRow(bucket: bucket)
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(bucket) }
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { buckets[$0] }.forEach(delete)
                    }
                    .onMove(perform: move)

                    Button("Add bucket", systemImage: "plus.circle.fill") {
                        showingNewBucket = true
                    }
                }

                Section {
                    NavigationLink {
                        SkippedView()
                    } label: {
                        LabeledContent("Not tracked", value: "\(skipped.count)")
                    }
                } footer: {
                    Text("People you skipped while sorting. You can send any of them back to be sorted.")
                }
            }
            .navigationTitle("Buckets")
            .toolbar {
                ToolbarItem {
                    Button("New bucket", systemImage: "plus") { showingNewBucket = true }
                }
            }
            .sheet(isPresented: $showingNewBucket) {
                NewBucketSheet()
            }
        }
    }

    /// People in a deleted bucket go back to the sorting queue.
    private func delete(_ bucket: Bucket) {
        for contact in bucket.contacts ?? [] { contact.resetTriage() }
        context.delete(bucket)
        try? context.save()
    }

    private func move(from source: IndexSet, to destination: Int) {
        var reordered = buckets
        reordered.move(fromOffsets: source, toOffset: destination)
        for (index, bucket) in reordered.enumerated() { bucket.sortOrder = index }
        try? context.save()
    }
}

private struct BucketRow: View {
    let bucket: Bucket

    var body: some View {
        HStack {
            Text(bucket.emoji).font(.title2)
            VStack(alignment: .leading) {
                Text(bucket.name).font(.headline)
                Text("\(bucket.cadenceDescription) · \(bucket.trackedCount) people")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct BucketEditor: View {
    @Bindable var bucket: Bucket
    @Query(sort: \Bucket.sortOrder) private var allBuckets: [Bucket]
    @State private var newReminderFor: [TrackedContact]?

    private var people: [TrackedContact] {
        (bucket.contacts ?? [])
            .filter { $0.status == .tracked }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField("Emoji", text: $bucket.emoji)
                TextField("Name", text: $bucket.name)
            }
            Section("Check in") {
                Toggle("Remind me", isOn: $bucket.sendsReminders)
                Stepper("Every \(bucket.cadenceDays) days", value: $bucket.cadenceDays, in: 1...365)
                    .disabled(!bucket.sendsReminders)
            }
            Section {
                if people.isEmpty {
                    Text("Nobody yet.").foregroundStyle(.secondary)
                }
                ForEach(people) { contact in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.displayName)
                            if let reminder = contact.deferredTo {
                                Text("Check-in waits for your reminder on \(reminder.dueAt.formatted(.dateTime.month().day()))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Menu {
                            Button("Add a reminder…", systemImage: "note.text.badge.plus") {
                                newReminderFor = [contact]
                            }
                            Divider()
                            ForEach(allBuckets.filter { $0 !== bucket }) { other in
                                Button("Move to \(other.label)") { contact.assign(to: other) }
                            }
                            Divider()
                            Button("Stop tracking", systemImage: "eye.slash") { contact.skip() }
                            Button("Sort again", systemImage: "arrow.uturn.backward") { contact.resetTriage() }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                }
            } header: {
                Text("People (\(people.count))")
            }
        }
        .formStyle(.grouped)
        .navigationTitle(bucket.name)
        .sheet(item: Binding(
            get: { newReminderFor.map(PeopleSelection.init) },
            set: { newReminderFor = $0?.people }
        )) { selection in
            ReminderEditorSheet(initialPeople: selection.people)
        }
        .task(id: editSignature) {
            // Save shortly after typing pauses.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? bucket.modelContext?.save()
        }
        .onDisappear { try? bucket.modelContext?.save() }
    }

    private var editSignature: String {
        [bucket.name, bucket.emoji, String(bucket.cadenceDays), String(bucket.sendsReminders)]
            .joined(separator: "\u{1F}")
    }
}

/// Wraps a list of people so it can drive `.sheet(item:)`.
private struct PeopleSelection: Identifiable {
    let people: [TrackedContact]
    var id: [PersistentIdentifier] { people.map(\.persistentModelID) }
}

private struct SkippedView: View {
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "skipped" })
    private var skipped: [TrackedContact]

    private var sorted: [TrackedContact] {
        skipped.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        List(sorted) { contact in
            HStack {
                Text(contact.displayName)
                Spacer()
                Button("Sort again") { contact.resetTriage() }
                    .buttonStyle(.bordered)
            }
        }
        .overlay {
            if skipped.isEmpty {
                ContentUnavailableView("Nobody skipped", systemImage: "person.crop.circle.badge.checkmark")
            }
        }
        .navigationTitle("Not tracked")
        .toolbar {
            ToolbarItem {
                Button("Sort all again") { skipped.forEach { $0.resetTriage() } }
                    .disabled(skipped.isEmpty)
            }
        }
    }
}
