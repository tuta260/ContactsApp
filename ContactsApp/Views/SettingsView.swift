import AppKit
import ServiceManagement
import SwiftData
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderMinutes") private var reminderMinutes = 600
    @AppStorage("notificationPermissionAsked") private var permissionAsked = false
    @State private var notificationStatus: UNAuthorizationStatus?

    @Query private var allContacts: [TrackedContact]

    private var engine: CheckInEngine { .shared }

    var body: some View {
        NavigationStack {
            Form {
                remindersSection
                messagesSection
                LoginItemSection()
                contactsSection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
        }
        .task(id: permissionAsked) {
            notificationStatus = await ReminderScheduler.authorizationStatus()
        }
        .onChange(of: remindersEnabled) { engine.scheduleReschedule() }
        .onChange(of: reminderMinutes) { engine.scheduleReschedule() }
    }

    // MARK: - Sections

    private var remindersSection: some View {
        Section {
            Toggle("Reminders", isOn: $remindersEnabled)
            DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                .disabled(!remindersEnabled)
            if remindersEnabled {
                notificationPermissionRow
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text("Check-ins arrive at this time; your own reminders arrive at the time you set. Each notification's Options menu lets you push it back a day, 3 days, a week, or to a date you pick. Set Check In's notification style to Persistent in System Settings → Notifications so they stay until you act.")
        }
    }

    private var messagesSection: some View {
        Section {
            switch engine.messagesAccess {
            case .granted:
                LabeledContent("Messages history", value: "Connected")
                if let scanned = engine.lastMessageScan {
                    LabeledContent("Last checked", value: scanned.formatted(.relative(presentation: .named)))
                }
            case .denied, .unknown:
                Text("Check In needs Full Disk Access to see when you last texted someone. It only reads the Messages database and never sends anything.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Open Full Disk Access") {
                        if let url = SystemLinks.fullDiskAccessSettings { openURL(url) }
                    }
                    Button("Show app in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                }
            case .failed(let message):
                Text("Couldn't read Messages: \(message)")
                    .foregroundStyle(.red)
            }
            Button("Check Messages now", systemImage: "arrow.clockwise") {
                Task {
                    await engine.scanMessages()
                    await engine.reschedule()
                }
            }
        } header: {
            Text("Messages")
        } footer: {
            Text("Every hour, and just before your reminder time, Check In looks at the last text you sent each person. If you've texted them since the last check-in, their next one moves to a full cycle from that text.")
        }
    }

    private var contactsSection: some View {
        Section {
            Button(engine.isSyncing ? "Scanning…" : "Re-scan contacts", systemImage: "arrow.clockwise") {
                Task { await engine.syncContacts() }
            }
            .disabled(engine.isSyncing)
            LabeledContent("Tracked", value: "\(count(.tracked))")
            LabeledContent("Not tracked", value: "\(count(.skipped))")
            LabeledContent("Still to sort", value: "\(count(.untriaged))")
        } header: {
            Text("Contacts")
        } footer: {
            Text("New contacts are picked up every time the app opens. Your sorting is never overwritten.")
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
                    engine.scheduleReschedule()
                }
            }
        case .denied:
            HStack {
                Text("Notifications are off for Check In.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open System Settings") {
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

/// Starts Check In when you log in so it sits in the menu bar and keeps
/// reminders and Messages checks running.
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
