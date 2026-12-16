import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// URLs for Messages, Mail and the system Settings panes.
enum SystemLinks {
    private static let bodyAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    static func sms(to number: String, body: String) -> URL? {
        let recipient = number.filter { $0.isNumber || $0 == "+" }
        guard !recipient.isEmpty else { return nil }
        let encoded = body.addingPercentEncoding(withAllowedCharacters: bodyAllowed) ?? ""
        return URL(string: "sms:\(recipient)&body=\(encoded)")
    }

    static func mail(to address: String, body: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [URLQueryItem(name: "body", value: body)]
        return components.url
    }

    static var contactsSettings: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }

    static var notificationSettings: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #else
        URL(string: UIApplication.openNotificationSettingsURLString)
        #endif
    }

    static var fullDiskAccessSettings: URL? {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    static func copyToClipboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
