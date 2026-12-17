import SwiftData
import SwiftUI

/// Creates a bucket.
struct NewBucketSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]

    @State private var name = ""
    @State private var emoji = "⭐️"
    @State private var sendsReminders = true
    @State private var cadenceDays = 30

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
                    Toggle("Remind me", isOn: $sendsReminders)
                    Stepper("Every \(cadenceDays) days", value: $cadenceDays, in: 1...365)
                        .disabled(!sendsReminders)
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
        .frame(minWidth: 400, minHeight: 320)
    }

    private func create() {
        context.insert(Bucket(
            name: trimmedName,
            emoji: emoji.trimmingCharacters(in: .whitespaces),
            cadenceDays: cadenceDays,
            sortOrder: (buckets.map(\.sortOrder).max() ?? -1) + 1,
            sendsReminders: sendsReminders
        ))
        try? context.save()
        dismiss()
    }
}
