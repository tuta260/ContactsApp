import SwiftData
import SwiftUI

/// Shows one unsorted contact at a time. Pick a bucket with a button or
/// the number keys; S skips, ⌘Z undoes.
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

    var body: some View {
        VStack(spacing: 24) {
            progressHeader

            if let contact = queue.first {
                ContactCard(contact: contact)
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
        }
    }

    private func controls(for contact: TrackedContact) -> some View {
        HStack {
            undoButton
            Spacer()
            Text("1–\(min(buckets.count, 9)) pick · S skip · ⌘Z undo")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Skip") {
                record(contact) { $0.skip() }
            }
            .keyboardShortcut("s", modifiers: [])
        }
    }

    private var undoButton: some View {
        Button("Undo", systemImage: "arrow.uturn.backward") {
            history.popLast()?.resetTriage()
        }
        .keyboardShortcut("z", modifiers: .command)
        .disabled(history.isEmpty)
    }

    private func record(_ contact: TrackedContact, _ change: (TrackedContact) -> Void) {
        change(contact)
        history.append(contact)
        if history.count > 50 { history.removeFirst() }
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
