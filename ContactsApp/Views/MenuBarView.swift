#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

/// The menu bar icon: shows how many people are due right now.
struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow
    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let due = tracked.filter(\.isDue).count
            HStack(spacing: 3) {
                Image(systemName: due > 0 ? "person.2.wave.2.fill" : "person.2.wave.2")
                if due > 0 { Text("\(due)") }
            }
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

    private var due: [TrackedContact] {
        tracked
            .filter(\.isDue)
            .sorted { ($0.nextDueDate ?? .distantFuture) < ($1.nextDueDate ?? .distantFuture) }
    }

    var body: some View {
        let due = due
        VStack(alignment: .leading, spacing: 10) {
            Text(due.isEmpty ? "You're all caught up" : "\(due.count) to check in with")
                .font(.headline)

            if !due.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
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
                }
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
#endif
