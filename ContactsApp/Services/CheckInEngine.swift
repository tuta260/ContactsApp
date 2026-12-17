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
/// reminder notifications up to date.
@Observable
final class CheckInEngine {
    static let shared = CheckInEngine()

    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    private(set) var isSyncing = false
    var syncError: String?
    private(set) var messagesAccess: MessagesAccess = .unknown
    private(set) var lastMessageScan: Date?
    /// How many check-ins and custom reminders are due now, for the menu bar.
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

        var items: [ReminderItem] = []
        var dueIDs: Set<String> = []

        for contact in trackedContacts() {
            guard let due = contact.nextDueDate, let bucket = contact.bucket else { continue }
            let item = ReminderItem(
                kind: .person,
                key: contact.matchKey,
                name: contact.givenName.isEmpty ? contact.displayName : contact.givenName,
                detail: bucket.label,
                lastContactedAt: contact.lastContactedAt,
                due: due,
                exactTime: contact.isSnoozedToExactTime
            )
            items.append(item)
            if contact.isDue { dueIDs.insert(item.id) }
        }

        for reminder in openCustomReminders() {
            let item: ReminderItem
            if let person = reminder.singlePerson {
                // Looks like their regular check-in, with your note added.
                item = ReminderItem(
                    kind: .custom,
                    key: reminder.id.uuidString,
                    name: person.givenName.isEmpty ? person.displayName : person.givenName,
                    detail: person.bucket?.label ?? "Reminder",
                    lastContactedAt: person.lastContactedAt,
                    due: reminder.dueAt,
                    exactTime: true,
                    note: reminder.title
                )
            } else {
                item = ReminderItem(
                    kind: .custom,
                    key: reminder.id.uuidString,
                    name: reminder.title,
                    detail: reminder.audienceDescription,
                    lastContactedAt: nil,
                    due: reminder.dueAt,
                    exactTime: true
                )
            }
            items.append(item)
            if reminder.isOverdue { dueIDs.insert(item.id) }
        }

        if dueNowCount != dueIDs.count { dueNowCount = dueIDs.count }
        let plan = ReminderScheduler.plan(items, minutesAfterMidnight: minutes)
        await ReminderScheduler.apply(plan, enabled: enabled, stillDue: dueIDs)
    }

    private func secondsUntilNextCheck() -> Double {
        let minutes = UserDefaults.standard.object(forKey: "reminderMinutes") as? Int ?? 600
        let slot = ReminderScheduler.nextSlot(after: .now, minutesAfterMidnight: minutes)
        var next = slot.timeIntervalSinceNow - 120
        // Also wake just before the next custom reminder, so a text sent in
        // the meantime is noticed first.
        if let soonest = openCustomReminders().map(\.dueAt).filter({ $0 > .now }).min() {
            next = min(next, soonest.timeIntervalSinceNow - 60)
        }
        return min(3600, max(60, next))
    }

    // MARK: - Notification buttons

    func handleNotification(action: String, kind: ReminderKind?, key: String?) {
        guard let kind, let key else { return }
        let router = AppRouter.shared

        switch kind {
        case .person:
            guard let contact = contact(matchKey: key) else { return }
            if let days = ReminderScheduler.Action.snoozeDays(action) {
                contact.snooze(days: days)
            } else if action == ReminderScheduler.Action.done {
                contact.markReachedOut()
            } else if action == ReminderScheduler.Action.pickDate {
                router.snoozeTarget = .person(key)
                router.showMainWindow()
            } else if action == ReminderScheduler.Action.message {
                SystemLinks.openConversation(phones: contact.phoneNumbers, emails: contact.emails)
            } else {
                router.requestedTab = .today
                router.showMainWindow()
            }

        case .custom:
            guard let reminder = customReminder(id: key) else { return }
            if let days = ReminderScheduler.Action.snoozeDays(action) {
                reminder.snooze(days: days)
            } else if action == ReminderScheduler.Action.done {
                reminder.complete()
            } else if action == ReminderScheduler.Action.pickDate {
                router.snoozeTarget = .custom(key)
                router.showMainWindow()
            } else if action == ReminderScheduler.Action.message, let person = reminder.singlePerson {
                SystemLinks.openConversation(phones: person.phoneNumbers, emails: person.emails)
            } else {
                router.requestedTab = .reminders
                router.showMainWindow()
            }
        }
    }

    // MARK: - Lookups

    func contact(matchKey: String) -> TrackedContact? {
        var descriptor = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.matchKey == matchKey })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func customReminder(id: String) -> CustomReminder? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        var descriptor = FetchDescriptor<CustomReminder>(predicate: #Predicate { $0.id == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func trackedContacts() -> [TrackedContact] {
        let tracked = FetchDescriptor<TrackedContact>(predicate: #Predicate { $0.statusRaw == "tracked" })
        return (try? context.fetch(tracked)) ?? []
    }

    private func openCustomReminders() -> [CustomReminder] {
        let open = FetchDescriptor<CustomReminder>(predicate: #Predicate { !$0.isDone })
        return (try? context.fetch(open)) ?? []
    }

    // MARK: - Storage

    static let storeURL: URL = {
        let folder = URL.applicationSupportDirectory.appending(path: "CheckIn", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "CheckIn.store")
    }()

    static let schema = Schema([Bucket.self, TrackedContact.self, CustomReminder.self])

    private static func makeContainer() -> ModelContainer {
        migrateFromSandboxIfNeeded(to: storeURL)
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL))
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
