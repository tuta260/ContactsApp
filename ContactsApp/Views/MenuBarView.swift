import AppKit
import SwiftData
import SwiftUI

/// The menu bar icon: shows how many things are due right now.
/// Kept deliberately simple: a TimelineView or @Query here sends the
/// status item into an endless redraw loop at launch.
struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let due = CheckInEngine.shared.dueNowCount
        HStack(spacing: 3) {
            Image(systemName: "person.2.wave.2")
            if due > 0 { Text("\(due)") }
        }
        .onAppear {
            // The menu bar icon is always alive, so it lends its openWindow
            // action to notification handlers that need to reopen the window.
            AppRouter.shared.openMainWindowAction = { openWindow(id: "main") }
        }
    }
}

/// The panel that drops down from the menu bar icon.
struct MenuBarPanel: View {
    @Environment(\.openWindow) private var openWindow
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]
    @Query(filter: #Predicate<CustomReminder> { !$0.isDone }, sort: \CustomReminder.dueAt)
    private var openReminders: [CustomReminder]

    var body: some View {
        let reminders = openReminders.filter(\.isOverdue)
        let due = tracked
            .filter(\.isDue)
            .sorted { ($0.nextDueDate ?? .distantFuture) < ($1.nextDueDate ?? .distantFuture) }
        let total = reminders.count + due.count

        VStack(alignment: .leading, spacing: 10) {
            Text(total == 0 ? "You're all caught up" : "\(total) due now")
                .font(.headline)

            ForEach(reminders.prefix(5)) { reminder in
                HStack {
                    Image(systemName: "note.text").foregroundStyle(.secondary)
                    VStack(alignment: .leading) {
                        Text(reminder.title).lineLimit(1)
                        Text(reminder.audienceDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Done") { reminder.complete() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }

            ForEach(due.prefix(8)) { contact in
                HStack {
                    Text(contact.bucket?.emoji ?? "")
                    Text(contact.displayName).lineLimit(1)
                    Spacer()
                    Button("Done") { contact.markReachedOut() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            if due.count > 8 {
                Text("and \(due.count - 8) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button("Open Check In") { openMainWindow() }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Quit Check In") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 300)
    }

    private func openMainWindow() {
        AppRouter.shared.requestedTab = .today
        openWindow(id: "main")
        NSApp.activate()
    }
}
