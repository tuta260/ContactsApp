import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case today, reminders, buckets, sort, settings
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    @Query(filter: #Predicate<TrackedContact> { $0.statusRaw == "tracked" })
    private var tracked: [TrackedContact]
    @Query(filter: #Predicate<CustomReminder> { !$0.isDone })
    private var openReminders: [CustomReminder]

    @State private var access = ContactsService.currentAccess()
    @State private var tab: AppTab = .today
    @State private var choseStartingTab = false
    @State private var router = AppRouter.shared

    private var engine: CheckInEngine { .shared }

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
            guard access == .granted else { return }
            await engine.syncContacts()
            chooseStartingTab()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                try? engine.context.save()
                return
            }
            // Pick up permission changes made in System Settings.
            access = ContactsService.currentAccess()
            Task { await engine.refreshFromForeground() }
        }
        .onChange(of: router.requestedTab) { _, requested in
            guard let requested, access == .granted else { return }
            tab = requested
            choseStartingTab = true
            router.requestedTab = nil
        }
        .sheet(item: $router.snoozeTarget) { target in
            SnoozeSheet(target: target)
        }
        .alert("Couldn't read contacts", isPresented: .constant(engine.syncError != nil)) {
            Button("OK") { engine.syncError = nil }
        } message: {
            Text(engine.syncError ?? "")
        }
    }

    private var mainTabs: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "bell", value: AppTab.today) {
                TodayView()
            }
            .badge(tracked.filter(\.isDue).count + openReminders.filter(\.isOverdue).count)
            Tab("Reminders", systemImage: "note.text", value: AppTab.reminders) {
                RemindersView()
            }
            Tab("Buckets", systemImage: "tray.2", value: AppTab.buckets) {
                BucketsView()
            }
            Tab("Sort", systemImage: "rectangle.stack.person.crop", value: AppTab.sort) {
                TriageView(isSyncing: engine.isSyncing, isActive: tab == .sort)
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
    }

    /// Once per launch: Sort while people are waiting to be sorted, otherwise
    /// Today (or wherever a notification or the menu bar asked for).
    private func chooseStartingTab() {
        guard !choseStartingTab else { return }
        choseStartingTab = true
        if let requested = router.requestedTab {
            tab = requested
            router.requestedTab = nil
            return
        }
        let waiting = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.statusRaw == "untriaged" })
        let unsorted = (try? engine.context.fetchCount(waiting)) ?? 0
        tab = unsorted > 0 ? .sort : .today
    }

    private func requestAccess() {
        Task {
            _ = await ContactsService.requestAccess()
            access = ContactsService.currentAccess()
            if access == .granted {
                await engine.syncContacts()
                chooseStartingTab()
            }
        }
    }
}

private struct PermissionView: View {
    let onContinue: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Sort your people", systemImage: "person.2.wave.2")
        } description: {
            Text("Check In goes through your contacts one at a time so you can put each person in a group. Your contacts stay on your Mac.")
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
            Text("Turn on Contacts access for Check In in System Settings, then come back.")
        } actions: {
            Button("Open System Settings") {
                if let url = SystemLinks.contactsSettings { openURL(url) }
            }
        }
    }
}
