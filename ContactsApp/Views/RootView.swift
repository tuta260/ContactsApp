import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case sort, today, buckets, settings
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]

    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderMinutes") private var reminderMinutes = 600
    @AppStorage("notificationPermissionAsked") private var permissionAsked = false

    @State private var access = ContactsService.currentAccess()
    @State private var isSyncing = false
    @State private var syncError: String?
    @State private var tab: AppTab = .sort
    @State private var choseStartingTab = false
    /// Bumped when the app comes to the foreground so reminders are rebuilt for the new day.
    @State private var foregroundTick = 0

    var body: some View {
        Group {
            switch access {
            case .granted:
                mainTabs
            case .notDetermined:
                PermissionView(onContinue: requestAccess)
            case .denied:
                DeniedView()
            }
        }
        .task {
            DefaultBuckets.seedIfNeeded(in: context)
            if access == .granted { await syncContacts() }
        }
        .task(id: reminderKey) {
            // Debounce so a burst of sorting only reschedules once.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await rescheduleReminders()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                // Belt and braces: flush anything unsaved when leaving the app.
                try? context.save()
                return
            }
            foregroundTick += 1
            // Pick up permission changes made in Settings while the app was in the background.
            let latest = ContactsService.currentAccess()
            if latest != access {
                access = latest
                if latest == .granted { Task { await syncContacts() } }
            }
        }
        .onChange(of: AppRouter.shared.requestedTab) { _, requested in
            guard let requested, access == .granted else { return }
            tab = requested
            choseStartingTab = true
            AppRouter.shared.requestedTab = nil
        }
        .alert("Couldn't read contacts", isPresented: .constant(syncError != nil)) {
            Button("OK") { syncError = nil }
        } message: {
            Text(syncError ?? "")
        }
    }

    private var mainTabs: some View {
        TabView(selection: $tab) {
            Tab("Sort", systemImage: "rectangle.stack.person.crop", value: AppTab.sort) {
                TriageView(isSyncing: isSyncing)
            }
            Tab("Today", systemImage: "bell", value: AppTab.today) {
                TodayView()
            }
            .badge(dueNowCount)
            Tab("Buckets", systemImage: "tray.2", value: AppTab.buckets) {
                BucketsView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(isSyncing: isSyncing) {
                    Task { await syncContacts() }
                }
            }
        }
    }

    // MARK: - Reminders

    private var dueNowCount: Int {
        tracked.filter(\.isDue).count
    }

    /// Changes whenever anything that affects the reminder schedule changes.
    private var reminderKey: Int {
        var hasher = Hasher()
        hasher.combine(remindersEnabled)
        hasher.combine(reminderMinutes)
        hasher.combine(permissionAsked)
        hasher.combine(foregroundTick)
        for contact in tracked {
            hasher.combine(contact.nextDueDate)
        }
        return hasher.finalize()
    }

    private func rescheduleReminders() async {
        let dues = tracked.compactMap { contact in
            contact.nextDueDate.map { (date: $0, name: contact.givenName.isEmpty ? contact.displayName : contact.givenName) }
        }
        let plan = ReminderScheduler.plan(dues: dues, minutesAfterMidnight: reminderMinutes)
        await ReminderScheduler.apply(plan, enabled: remindersEnabled, dueNow: dueNowCount)
    }

    // MARK: - Contacts

    private func requestAccess() {
        Task {
            _ = await ContactsService.requestAccess()
            access = ContactsService.currentAccess()
            if access == .granted { await syncContacts() }
        }
    }

    private func syncContacts() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let snapshots = try await ContactsService.fetchAll()
            try ContactImporter.sync(snapshots, into: context)
        } catch {
            syncError = error.localizedDescription
        }
        chooseStartingTab()
    }

    /// Once per launch: start on Sort while people are waiting to be sorted,
    /// otherwise on Today.
    private func chooseStartingTab() {
        guard !choseStartingTab else { return }
        choseStartingTab = true
        if let requested = AppRouter.shared.requestedTab {
            // Launched by tapping a reminder or the menu bar.
            tab = requested
            AppRouter.shared.requestedTab = nil
            return
        }
        let waiting = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.statusRaw == "untriaged" })
        let unsorted = (try? context.fetchCount(waiting)) ?? 0
        tab = unsorted > 0 ? .sort : .today
    }
}

private struct PermissionView: View {
    let onContinue: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Sort your people", systemImage: "person.2.wave.2")
        } description: {
            Text("Check In goes through your contacts one at a time so you can put each person in a group. Your contacts stay on your devices.")
        } actions: {
            Button("Allow Contacts Access", action: onContinue)
                .buttonStyle(.borderedProminent)
        }
    }
}

private struct DeniedView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Contacts access is off", systemImage: "person.crop.circle.badge.xmark")
        } description: {
            Text("Turn on Contacts access for Check In in Settings, then come back.")
        } actions: {
            Button("Open Settings") {
                if let url = SystemLinks.contactsSettings { openURL(url) }
            }
        }
    }
}
