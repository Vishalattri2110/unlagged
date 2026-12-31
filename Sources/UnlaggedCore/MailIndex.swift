import Foundation
import SQLite3

/// Compacts the list Mail keeps of your messages. The messages aren't touched.
public enum MailIndex {
    public enum Outcome: Sendable, Equatable {
        case done(saved: Int64)
        case noAccess
        case failed
    }

    /// Mail must be closed first. The caller checks that.
    public static func tidy(home: URL) -> Outcome {
        guard let index = find(home: home) else { return .noAccess }
        return compact(index)
    }

    /// Mail's folder name goes up with macOS versions, so take the highest.
    static func find(home: URL) -> URL? {
        let mail = home.appendingPathComponent("Library/Mail")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: mail.path)) ?? []
        let versions = names.filter { $0.hasPrefix("V") }.compactMap { Int($0.dropFirst()) }
        guard let latest = versions.max() else { return nil }
        let index = mail.appendingPathComponent("V\(latest)/MailData/Envelope Index")
        return FileManager.default.isReadableFile(atPath: index.path) ? index : nil
    }

    /// SQLite finishes the whole job or leaves the file as it was.
    static func compact(_ file: URL) -> Outcome {
        let before = size(file)
        var database: OpaquePointer?
        guard sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return .noAccess
        }
        sqlite3_busy_timeout(database, 2_000)
        let worked = isHealthy(database)
            && sqlite3_exec(database, "VACUUM", nil, nil, nil) == SQLITE_OK
        // Closing writes out the last changes, so measure only after that.
        sqlite3_close(database)
        return worked ? .done(saved: max(0, before - size(file))) : .failed
    }

    /// Asks the disk each time. A URL remembers the size it saw first.
    private static func size(_ file: URL) -> Int64 {
        let details = try? FileManager.default.attributesOfItem(atPath: file.path)
        return (details?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func isHealthy(_ database: OpaquePointer?) -> Bool {
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &query, nil) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW, let text = sqlite3_column_text(query, 0)
        else { return false }
        return String(cString: text) == "ok"
    }
}
