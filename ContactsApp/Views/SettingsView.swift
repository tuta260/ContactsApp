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
