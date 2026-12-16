import Contacts
import Foundation

/// A plain, thread-safe copy of the fields we need from a `CNContact`.
nonisolated struct ContactSnapshot: Sendable {
    let identifier: String
    let givenName: String
    let familyName: String
    let organization: String
    let phoneNumbers: [String]
    let emails: [String]

    /// Only contacts with a first or last name are people worth sorting.
    /// Number-only entries and businesses are left out.
    var hasPersonName: Bool {
        !givenName.trimmingCharacters(in: .whitespaces).isEmpty
            || !familyName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Same person → same key on Mac and iPhone, even though
    /// `CNContact.identifier` differs between devices.
    var matchKey: String {
        if let phone = phoneNumbers.first {
            let digits = phone.filter(\.isNumber)
            if digits.count >= 7 { return "tel:" + String(digits.suffix(10)) }
        }
        if let email = emails.first {
            return "email:" + email.lowercased().trimmingCharacters(in: .whitespaces)
        }
        let name = [givenName, familyName, organization]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
        return "name:" + name
    }
}

enum ContactsAccess {
    case notDetermined
    case granted
    case denied
}

nonisolated enum ContactsService {
    static func currentAccess() -> ContactsAccess {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined { return .notDetermined }
        if status == .denied || status == .restricted { return .denied }
        return .granted // .authorized, or .limited on iOS
    }

    static func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Reads every contact off the main thread.
    static func fetchAll() async throws -> [ContactSnapshot] {
        try await Task.detached(priority: .userInitiated) {
            try enumerateAll()
        }.value
    }

    private static func enumerateAll() throws -> [ContactSnapshot] {
        let keys = [
            CNContactGivenNameKey,
            CNContactFamilyNameKey,
            CNContactOrganizationNameKey,
            CNContactPhoneNumbersKey,
            CNContactEmailAddressesKey,
        ] as [CNKeyDescriptor]

        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .givenName

        var results: [ContactSnapshot] = []
        try CNContactStore().enumerateContacts(with: request) { contact, _ in
            results.append(ContactSnapshot(
                identifier: contact.identifier,
                givenName: contact.givenName,
                familyName: contact.familyName,
                organization: contact.organizationName,
                phoneNumbers: contact.phoneNumbers.map { $0.value.stringValue },
                emails: contact.emailAddresses.map { $0.value as String }
            ))
        }
        return results
    }
}
