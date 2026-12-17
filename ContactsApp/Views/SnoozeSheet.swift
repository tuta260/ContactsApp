import SwiftUI

/// "Pick a date…" from a notification: push a check-in or custom reminder
/// to a specific date and time.
struct SnoozeSheet: View {
    let target: SnoozeTarget

    @Environment(\.dismiss) private var dismiss
    @State private var date = ReminderEditorSheet.defaultDate(daysAhead: 1)

    private var engine: CheckInEngine { .shared }

    private var subject: String {
        switch target {
        case .person(let key):
            engine.contact(matchKey: key)?.displayName ?? "this person"
        case .custom(let id):
            engine.customReminder(id: id)?.title ?? "this reminder"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Remind me", selection: $date, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                    HStack {
                        ForEach([(1, "Tomorrow"), (3, "3 days"), (7, "1 week"), (14, "2 weeks"), (30, "1 month")], id: \.0) { days, label in
                            Button(label) { date = ReminderEditorSheet.defaultDate(daysAhead: days) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                } header: {
                    Text("Push back \(subject)")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Remind me later")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Remind me then", action: save)
                }
            }
        }
        .frame(minWidth: 420, minHeight: 520)
    }

    private func save() {
        switch target {
        case .person(let key):
            engine.contact(matchKey: key)?.snooze(until: date)
        case .custom(let id):
            engine.customReminder(id: id)?.snooze(until: date)
        }
        dismiss()
    }
}
