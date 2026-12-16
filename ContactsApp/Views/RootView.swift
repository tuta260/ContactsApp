import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case sort, today, buckets
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var access = ContactsService.currentAccess()
    @State private var isSyncing = false
    @State private var syncError: String?
    @State private var tab: AppTab = .sort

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
        .onChange(of: scenePhase) { _, phase in
            // Pick up permission changes made in Settings while the app was in the background.
            guard phase == .active else { return }
            let latest = ContactsService.currentAccess()
            if latest != access {
                access = latest
                if latest == .granted { Task { await syncContacts() } }
            }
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
            Tab("Buckets", systemImage: "tray.2", value: AppTab.buckets) {
                BucketsView()
            }
        }
    }

    private func requestAccess() {
        Task {
            _ = await ContactsService.requestAccess()
            access = ContactsService.currentAccess()
            if access == .granted { await syncContacts() }
        }
    }

    private func syncContacts() async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let snapshots = try await ContactsService.fetchAll()
            try ContactImporter.sync(snapshots, into: context)
        } catch {
            syncError = error.localizedDescription
        }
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
                if let url = settingsURL { openURL(url) }
            }
        }
    }

    private var settingsURL: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}
