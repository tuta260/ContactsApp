import Foundation
import SwiftData

enum ContactImporter {
    /// Adds new address-book contacts as untriaged and refreshes the details
    /// of ones we already know. Contacts without a first or last name are
    /// left out. Sorting decisions are never overwritten.
    /// Returns how many new contacts were added.
    @discardableResult
    static func sync(_ snapshots: [ContactSnapshot], into context: ModelContext) throws -> Int {
        var existing = try context.fetch(FetchDescriptor<TrackedContact>())

        // Drop unsorted, nameless entries imported by earlier versions.
        // Anything already sorted is kept.
        for contact in existing where contact.status == .untriaged && !contact.hasPersonName {
            context.delete(contact)
        }
        existing.removeAll { $0.isDeleted }

        var byKey = Dictionary(existing.map { ($0.matchKey, $0) }, uniquingKeysWith: { first, _ in first })

        var added = 0
        for snapshot in snapshots where snapshot.hasPersonName {
            let key = snapshot.matchKey
            if let known = byKey[key] {
                known.update(from: snapshot)
            } else {
                let contact = TrackedContact(snapshot: snapshot)
                context.insert(contact)
                byKey[key] = contact
                added += 1
            }
        }
        try context.save()
        return added
    }
}
