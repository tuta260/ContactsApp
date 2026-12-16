import SwiftData
import SwiftUI
import UserNotifications

struct SettingsView: View {
    let isSyncing: Bool
    let onRescan: () -> Void

    @Environment(\.openURL) private var openURL
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderMinutes") private var reminderMinutes = 600
    @AppStorage("notificationPermissionAsked") private var permissionAsked = false
    @State private var notificationStatus: UNAuthorizationStatus?

    @Query private var allContacts: [TrackedContact]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Daily reminder", isOn: $remindersEnabled)
                    DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                        .disabled(!remindersEnabled)
                    if remindersEnabled {
                        notificationPermissionRow
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("One notification a day listing who's due. The app icon shows how many people are due now.")
                }

                #if os(macOS)
                LoginItemSection()
                #endif

                Section {
                    Button(isSyncing ? "Scanning…" : "Re-scan contacts", systemImage: "arrow.clockwise", action: onRescan)
                        .disabled(isSyncing)
                    LabeledContent("Tracked", value: "\(count(.tracked))")
                    LabeledContent("Not tracked", value: "\(count(.skipped))")
                    LabeledContent("Still to sort", value: "\(count(.untriaged))")
                } header: {
                    Text("Contacts")
                } footer: {
                    Text("New contacts are picked up every time the app opens. Your sorting is never overwritten.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
        }
        .task(id: permissionAsked) {
            notificationStatus = await ReminderScheduler.authorizationStatus()
        }
    }

    @ViewBuilder
    private var notificationPermissionRow: some View {
        switch notificationStatus {
        case .notDetermined:
            Button("Allow notifications") {
                Task {
                    _ = await ReminderScheduler.requestPermission()
                    permissionAsked = true
                    notificationStatus = await ReminderScheduler.authorizationStatus()
                }
            }
        case .denied:
            HStack {
                Text("Notifications are off for Check In.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Settings") {
                    if let url = SystemLinks.notificationSettings { openURL(url) }
                }
            }
        default:
            EmptyView()
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            let day = Calendar.current.startOfDay(for: .now)
            return Calendar.current.date(byAdding: .minute, value: reminderMinutes, to: day) ?? day
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderMinutes = (parts.hour ?? 10) * 60 + (parts.minute ?? 0)
        }
    }

    private func count(_ status: TriageStatus) -> Int {
        allContacts.filter { $0.status == status }.count
    }
}

#if os(macOS)
import ServiceManagement

/// Starts Check In when you log in so it sits in the menu bar and keeps
/// the reminder schedule fresh.
private struct LoginItemSection: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Toggle("Open at login", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: setEnabled
            ))
            if status == .requiresApproval {
                HStack {
                    Text("Approve Check In under Login Items to finish.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        } header: {
            Text("Mac")
        } footer: {
            Text("Check In lives in the menu bar and shows how many people are due. Closing the window keeps it running there; use Quit in the menu bar to stop it.")
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't change the login item: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}
#endif
