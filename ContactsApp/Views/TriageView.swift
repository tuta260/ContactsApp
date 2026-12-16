import SwiftData
import SwiftUI

/// Shows one unsorted contact at a time. Pick a bucket with a button, the
/// number keys, or your voice. S skips, ⌘Z undoes, M toggles the mic.
struct TriageView: View {
    let isSyncing: Bool

    private static var queueDescriptor: FetchDescriptor<TrackedContact> {
        let untriaged: Predicate<TrackedContact> = #Predicate { $0.statusRaw == "untriaged" }
        let byGiven = SortDescriptor<TrackedContact>(\.givenName)
        let byFamily = SortDescriptor<TrackedContact>(\.familyName)
        return FetchDescriptor(predicate: untriaged, sortBy: [byGiven, byFamily])
    }

    @Query(TriageView.queueDescriptor) private var queue: [TrackedContact]
    @Query private var allContacts: [TrackedContact]
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]

    /// Most recent decisions, newest last, for undo.
    @State private var history: [TrackedContact] = []
    @State private var voice = VoiceSorter()
    @State private var showingNewBucket = false

    var body: some View {
        VStack(spacing: 20) {
            progressHeader

            if let contact = queue.first {
                ContactCard(contact: contact)
                voiceStatus
                bucketGrid(for: contact)
                controls(for: contact)
            } else if isSyncing {
                Spacer()
                ProgressView("Reading your contacts…")
                Spacer()
            } else {
                Spacer()
                ContentUnavailableView(
                    "Everyone's sorted",
                    systemImage: "checkmark.seal",
                    description: Text("New contacts will show up here automatically.")
                )
                if !history.isEmpty { undoButton }
                Spacer()
            }
        }
        .padding()
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .onChange(of: voice.utterance) { _, utterance in
            if let utterance { handleVoice(utterance.text) }
        }
        .onChange(of: queue.first?.persistentModelID) {
            voice.reset()
        }
        .onChange(of: queue.isEmpty) { _, isEmpty in
            if isEmpty { voice.stop() }
        }
        .task(id: buckets.map(\.keywords)) {
            voice.contextualStrings = buckets.flatMap { [$0.name] + $0.keywords }
        }
        .onDisappear { voice.stop() }
        .sheet(isPresented: $showingNewBucket) {
            NewBucketSheet(contactName: queue.first.map(firstName)) { bucket, addContact in
                if addContact, let contact = queue.first {
                    record(contact) { $0.assign(to: bucket) }
                }
            }
        }
    }

    private func firstName(_ contact: TrackedContact) -> String {
        contact.givenName.isEmpty ? contact.displayName : contact.givenName
    }

    // MARK: - Pieces

    private var progressHeader: some View {
        let total = allContacts.count
        let done = total - queue.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Sorting contacts").font(.headline)
                Spacer()
                Text("\(done) of \(total)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(done), total: Double(max(total, 1)))
        }
    }

    @ViewBuilder
    private var voiceStatus: some View {
        if voice.isListening {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: true)
                    .foregroundStyle(.tint)
                Text(voice.transcript.isEmpty
                    ? "Listening… say a bucket, \"skip\", or \"undo\""
                    : "“\(voice.transcript)”")
                    .lineLimit(1)
                    .foregroundStyle(voice.transcript.isEmpty ? .secondary : .primary)
            }
            .font(.callout)
        } else if let error = voice.errorMessage {
            Text(error)
                .font(.callout)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }

    private func bucketGrid(for contact: TrackedContact) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
            ForEach(Array(buckets.enumerated()), id: \.element.persistentModelID) { index, bucket in
                Button {
                    record(contact) { $0.assign(to: bucket) }
                } label: {
                    HStack {
                        Text(bucket.emoji)
                        Text(bucket.name).lineLimit(1)
                        Spacer(minLength: 4)
                        if index < 9 {
                            Text("\(index + 1)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .modifier(NumberShortcut(index: index))
            }

            Button {
                voice.stop()
                showingNewBucket = true
            } label: {
                HStack {
                    Image(systemName: "plus")
                    Text("New bucket")
                    Spacer(minLength: 4)
                    Text("N")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(.secondary)
            .keyboardShortcut("n", modifiers: [])
        }
    }

    private func controls(for contact: TrackedContact) -> some View {
        VStack(spacing: 10) {
            HStack {
                undoButton
                Spacer()
                Button {
                    Task { await voice.toggle() }
                } label: {
                    Label(voice.isListening ? "Stop listening" : "Sort by voice",
                          systemImage: voice.isListening ? "mic.fill" : "mic")
                }
                .buttonStyle(.borderedProminent)
                .tint(voice.isListening ? .red : .accentColor)
                .keyboardShortcut("m", modifiers: [])
                Spacer()
                Button("Skip") {
                    record(contact) { $0.skip() }
                }
                .keyboardShortcut("s", modifiers: [])
            }
            Text("1–\(min(buckets.count, 9)) pick · N new bucket · S skip · ⌘Z undo · M mic")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var undoButton: some View {
        Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
            .keyboardShortcut("z", modifiers: .command)
            .disabled(history.isEmpty)
    }

    // MARK: - Actions

    private func record(_ contact: TrackedContact, _ change: (TrackedContact) -> Void) {
        change(contact)
        history.append(contact)
        if history.count > 50 { history.removeFirst() }
    }

    private func undo() {
        history.popLast()?.resetTriage()
    }

    private func handleVoice(_ text: String) {
        let vocabulary = VoiceMatcher.vocabulary(
            names: buckets.map(\.name),
            keywords: buckets.map(\.keywords)
        )
        guard let command = VoiceMatcher.match(text, in: vocabulary) else { return }
        switch command {
        case .bucket(let index):
            guard let contact = queue.first, let bucket = buckets[safe: index] else { return }
            record(contact) { $0.assign(to: bucket) }
        case .skip:
            guard let contact = queue.first else { return }
            record(contact) { $0.skip() }
        case .undo:
            undo()
            voice.reset()
        }
    }
}

/// Binds bucket N to the number key N (first nine buckets only).
private struct NumberShortcut: ViewModifier {
    let index: Int

    func body(content: Content) -> some View {
        if index < 9 {
            content.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
        } else {
            content
        }
    }
}

private struct ContactCard: View {
    let contact: TrackedContact

    var body: some View {
        VStack(spacing: 10) {
            Text(initials)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .frame(width: 96, height: 96)
                .background(.tint.opacity(0.15), in: Circle())

            Text(contact.displayName)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)

            if !contact.organization.isEmpty, contact.displayName != contact.organization {
                Text(contact.organization).foregroundStyle(.secondary)
            }

            VStack(spacing: 2) {
                ForEach(contact.phoneNumbers.prefix(2), id: \.self) { Text($0) }
                ForEach(contact.emails.prefix(2), id: \.self) { Text($0) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private var initials: String {
        let letters = [contact.givenName, contact.familyName].compactMap(\.first)
        if !letters.isEmpty { return String(letters) }
        return String(contact.displayName.prefix(1))
    }
}
