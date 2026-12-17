import AppKit
import Foundation

/// URLs for Messages, Mail and System Settings panes.
enum SystemLinks {
    /// Opens Messages to this person (first phone number), or Mail if they
    /// only have an email address.
    static func openConversation(phones: [String], emails: [String]) {
        if let phone = phones.first {
            let recipient = phone.filter { $0.isNumber || $0 == "+" }
            if let url = URL(string: "sms:\(recipient)") {
                NSWorkspace.shared.open(url)
                return
            }
        }
        if let email = emails.first, let url = URL(string: "mailto:\(email)") {
            NSWorkspace.shared.open(url)
        }
    }

    static var contactsSettings: URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")
    }

    static var notificationSettings: URL? {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }

    static var fullDiskAccessSettings: URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }
}
