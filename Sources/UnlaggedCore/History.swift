import Foundation

/// One finished cleanup. Keeps totals only, never file names.
public struct CleanRecord: Codable, Identifiable, Sendable {
    public let date: Date
    public let items: Int
    public let bytes: Int64
    /// Missing in history saved by older versions.
    public let kind: String?
    public var id: Date { date }

    public init(date: Date, items: Int, bytes: Int64, kind: String? = nil) {
        self.date = date
        self.items = items
        self.bytes = bytes
        self.kind = kind
    }

    public struct Total: Identifiable, Sendable {
        public let kind: String
        public let bytes: Int64
        public var id: String { kind }
    }

    public static func totals(_ records: [CleanRecord]) -> [Total] {
        Dictionary(grouping: records) { $0.kind ?? "Other" }
            .map { kind, records in
                Total(kind: kind, bytes: records.reduce(Int64(0)) { $0 + $1.bytes })
            }
            .sorted { $0.bytes > $1.bytes }
    }
}

public enum LowSpace {
    /// Below a tenth of the disk, and at most one warning a day.
    public static func shouldWarn(_ disk: DiskSpace, last: Date?, now: Date = Date()) -> Bool {
        guard disk.total > 0, Double(disk.free) / Double(disk.total) < 0.1 else { return false }
        guard let last else { return true }
        return now.timeIntervalSince(last) >= 86_400
    }
}
