import Foundation
import SQLite3

/// Reads the Messages app's local database (read-only) to find the last time
/// you sent a message to each phone number or email. Needs Full Disk Access.
nonisolated enum MessagesReader {
    enum ReadError: Error {
        case noAccess
        case failed(String)
    }

    static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Messages/chat.db")
    }

    /// Most recent message *you sent* in a one-to-one conversation, keyed by
    /// `handleKey` ("tel:<last 10 digits>" or "email:<lowercased>").
    static func lastSentDates(databaseURL: URL = defaultDatabaseURL) throws -> [String: Date] {
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK else { throw classify(opened, db) }

        // In one-to-one chats, messages you send carry the other person's handle.
        let sql = """
            SELECT h.id, MAX(m.date)
            FROM message m
            JOIN handle h ON h.ROWID = m.handle_id
            WHERE m.is_from_me = 1
            GROUP BY h.id
            """
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK else { throw classify(prepared, db) }

        var result: [String: Date] = [:]
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw classify(step, db) }
            guard let text = sqlite3_column_text(statement, 0) else { continue }
            let key = handleKey(String(cString: text))
            let date = messageDate(sqlite3_column_int64(statement, 1))
            if let existing = result[key], existing >= date { continue }
            result[key] = date
        }
        return result
    }

    /// Normalizes a Messages handle or a contact's phone/email to one key.
    static func handleKey(_ raw: String) -> String {
        if raw.contains("@") {
            return "email:" + raw.lowercased().trimmingCharacters(in: .whitespaces)
        }
        return "tel:" + String(raw.filter(\.isNumber).suffix(10))
    }

    /// Messages stores dates since 2001-01-01, in nanoseconds on modern macOS
    /// and in seconds on very old databases.
    static func messageDate(_ raw: Int64) -> Date {
        let seconds = raw > 1_000_000_000_000 ? Double(raw) / 1_000_000_000 : Double(raw)
        return Date(timeIntervalSinceReferenceDate: seconds)
    }

    private static func classify(_ code: Int32, _ db: OpaquePointer?) -> ReadError {
        let primary = code & 0xFF
        if primary == SQLITE_CANTOPEN || primary == SQLITE_AUTH || primary == SQLITE_PERM {
            return .noAccess
        }
        let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite error \(code)"
        if message.localizedCaseInsensitiveContains("authorization denied")
            || message.localizedCaseInsensitiveContains("unable to open") {
            return .noAccess
        }
        return .failed(message)
    }
}
