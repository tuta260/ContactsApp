import AppKit
import Foundation
import Observation
import SwiftData
import UserNotifications

enum MessagesAccess: Equatable {
    case unknown
    case granted
    case denied
    case failed(String)
}

/// Runs for as long as the app does (including when only the menu bar icon is
/// showing): imports contacts, checks Messages for recent texts, and keeps the
/// per-person reminder notifications up to date.
@Observable
final class CheckInEngine {
    static let shared = CheckInEngine()

    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    private(set) var isSyncing = false
    var syncError: String?
    private(set) var messagesAccess: MessagesAccess = .unknown
    private(set) var lastMessageScan: Date?
    /// How many people are due right now, for the menu bar icon.
    private(set) var dueNowCount = 0

    @ObservationIgnored private var started = false
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: NSObjectProtocol?

    private init() {
        container = Self.makeContainer()
    }

    /// Called once at launch.
    func start() {
        guard !started else { return }
        started = true
        ReminderScheduler.registerActions()
        DefaultBuckets.seedIfNeeded(in: context)

        // Every change in the app is saved right away; reschedule after each.
        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleReschedule() }
        }

        loopTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    /// Imports at launch, then checks Messages and refreshes reminders every
    /// hour, plus a couple of minutes before each daily reminder time.
    private func runLoop() async {
        if ContactsService.currentAccess() == .granted {
            await syncContacts()
        }
        while !Task.isCancelled {
            await scanMessages()
            await reschedule()
            try? await Task.sleep(for: .seconds(secondsUntilNextCheck()))
        }
    }

    /// When the window comes to the front.
    func refreshFromForeground() async {
        if ContactsService.currentAccess() == .granted { await syncContacts() }
        await scanMessages()
        await reschedule()
    }

    // MARK: - Contacts

    /// Concurrent callers wait for the same import rather than starting another.
    func syncContacts() async {
        if let syncTask {
            await syncTask.value
            return
        }
        let task = Task { await performSync() }
        syncTask = task
        await task.value
        syncTask = nil
    }

    private func performSync() async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let snapshots = try await ContactsService.fetchAll()
            try ContactImporter.sync(snapshots, into: context)
        } catch {
            syncError = error.localizedDescription
        }
    }

    // MARK: - Messages

    /// Moves each tracked person's "last reached out" forward to the last
    /// time you texted them, which pushes their next check-in out by one
    /// full cadence for their bucket.
    func scanMessages() async {
        let sent: [String: Date]
        do {
            sent = try await Task.detached(priority: .utility) {
                try MessagesReader.lastSentDates()
            }.value
        } catch MessagesReader.ReadError.noAccess {
            messagesAccess = .denied
            return
        } catch MessagesReader.ReadError.failed(let message) {
            messagesAccess = .failed(message)
            return
        } catch {
            messagesAccess = .failed(error.localizedDescription)
            return
        }

        messagesAccess = .granted
        lastMessageScan = .now

        var changed = false
        for contact in trackedContacts() {
            let keys = (contact.phoneNumbers + contact.emails).map(MessagesReader.handleKey)
            guard let latest = keys.compactMap({ sent[$0] }).max() else { continue }
            if latest > (contact.lastContactedAt ?? .distantPast) {
                contact.lastContactedAt = latest
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    // MARK: - Reminders

    /// Debounced so a burst of changes reschedules once.
    func scheduleReschedule() {
        rescheduleTask?.cancel()
        rescheduleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.reschedule()
        }
    }

    func reschedule() async {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "remindersEnabled") as? Bool ?? true
        let minutes = defaults.object(forKey: "reminderMinutes") as? Int ?? 600

        let tracked = trackedContacts()
        let items = tracked.compactMap { contact -> ReminderItem? in
            guard let due = contact.nextDueDate, let bucket = contact.bucket else { return nil }
            return ReminderItem(
                matchKey: contact.matchKey,
                name: contact.givenName.isEmpty ? contact.displayName : contact.givenName,
                bucketLabel: "\(bucket.emoji) \(bucket.name)",
                due: due,
                lastContactedAt: contact.lastContactedAt
            )
        }
        let dueKeys = Set(tracked.filter(\.isDue).map(\.matchKey))
        if dueNowCount != dueKeys.count { dueNowCount = dueKeys.count }
        let plan = ReminderScheduler.plan(items, minutesAfterMidnight: minutes)
        await ReminderScheduler.apply(plan, enabled: enabled, stillDue: dueKeys)
    }

    private func secondsUntilNextCheck() -> Double {
        let minutes = UserDefaults.standard.object(forKey: "reminderMinutes") as? Int ?? 600
        let slot = ReminderScheduler.nextSlot(after: .now, minutesAfterMidnight: minutes)
        let untilJustBefore = slot.timeIntervalSinceNow - 120
        return min(3600, max(60, untilJustBefore))
    }

    // MARK: - Notification actions

    func handleNotification(action: String, matchKey: String?) {
        guard let matchKey, let contact = contact(matchKey: matchKey) else { return }
        switch action {
        case ReminderScheduler.Action.snooze:
            contact.snooze(days: 1)
        case ReminderScheduler.Action.done:
            contact.markReachedOut()
        default:
            // "Message" or a tap on the notification itself.
            AppRouter.shared.messageMatchKey = matchKey
            AppRouter.shared.requestedTab = .today
            AppRouter.shared.showMainWindow()
        }
    }

    // MARK: - Helpers

    private func trackedContacts() -> [TrackedContact] {
        let tracked = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.statusRaw == "tracked" })
        return (try? context.fetch(tracked)) ?? []
    }

    private func contact(matchKey: String) -> TrackedContact? {
        var descriptor = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.matchKey == matchKey })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private static func makeContainer() -> ModelContainer {
        let fileManager = FileManager.default
        let folder = URL.applicationSupportDirectory.appending(path: "CheckIn", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let storeURL = folder.appending(path: "CheckIn.store")
        migrateFromSandboxIfNeeded(to: storeURL)
        do {
            return try ModelContainer(
                for: Bucket.self, TrackedContact.self,
                configurations: ModelConfiguration(url: storeURL)
            )
        } catch {
            fatalError("Couldn't open the Check In database: \(error)")
        }
    }

    /// Earlier builds ran in the app sandbox and kept their data in the
    /// sandbox container. Copy it over once so no sorting is lost.
    private static func migrateFromSandboxIfNeeded(to storeURL: URL) {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: storeURL.path) else { return }
        let oldStore = fileManager.homeDirectoryForCurrentUser.appending(
            path: "Library/Containers/com.tuta260.ContactsApp/Data/Library/Application Support/default.store"
        )
        guard fileManager.fileExists(atPath: oldStore.path) else { return }
        for suffix in ["", "-shm", "-wal"] {
            let source = URL(fileURLWithPath: oldStore.path + suffix)
            let destination = URL(fileURLWithPath: storeURL.path + suffix)
            if fileManager.fileExists(atPath: source.path) {
                try? fileManager.copyItem(at: source, to: destination)
            }
        }
    }
}
