import SwiftData
import SwiftUI

/// Creates a bucket. When opened while sorting, it can also put the
/// current contact straight into the new bucket.
struct NewBucketSheet: View {
    /// First name of the contact being sorted, if opened from the sort screen.
    var contactName: String?
    var onCreated: (_ bucket: Bucket, _ addContact: Bool) -> Void = { _, _ in }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]

    @State private var name = ""
    @State private var emoji = "⭐️"
    @State private var cadenceDays = 30
    @State private var template = "Hey {firstName}! How's it going?"
    @State private var keywordText = ""
    @State private var addContact = true

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Emoji", text: $emoji)
                    TextField("e.g. Club teammates", text: $name)
                }
                Section("Check in") {
                    Stepper("Every \(cadenceDays) days", value: $cadenceDays, in: 1...365)
                }
                Section {
                    TextEditor(text: $template)
                        .frame(minHeight: 80)
                } header: {
                    Text("Message template")
                } footer: {
                    Text("{firstName} is replaced with the person's first name.")
                }
                Section {
                    TextField("e.g. club, team", text: $keywordText)
                } header: {
                    Text("Voice keywords")
                } footer: {
                    Text("The bucket's name always works. Add other words separated by commas.")
                }
                if let contactName {
                    Section {
                        Toggle("Put \(contactName) in this bucket", isOn: $addContact)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New bucket")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create)
                        .disabled(trimmedName.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func create() {
        let bucket = Bucket(
            name: trimmedName,
            emoji: emoji.trimmingCharacters(in: .whitespaces),
            cadenceDays: cadenceDays,
            messageTemplate: template,
            sortOrder: (buckets.map(\.sortOrder).max() ?? -1) + 1,
            keywords: keywordText
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        )
        context.insert(bucket)
        try? context.save()
        onCreated(bucket, contactName != nil && addContact)
        dismiss()
    }
}
