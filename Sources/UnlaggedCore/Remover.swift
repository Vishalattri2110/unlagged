import Foundation

public struct RemovalReport: Sendable {
    public struct Failure: Identifiable, Sendable {
        public let id: String
        public let reason: String
    }

    public var movedPaths: Set<String> = []
    public var movedBytes: Int64 = 0
    public var failures: [Failure] = []
}

/// Moves items to the Trash. Files are never deleted permanently. The
/// permanent actions (simulators, snapshots, emptying the Trash) live elsewhere
/// and each has its own warning.
public struct Remover: Sendable {
    let safety: SafetyGuard

    public init(safety: SafetyGuard) {
        self.safety = safety
    }

    public func moveToTrash(_ items: [CleanItem], scope: SafetyGuard.Scope) -> RemovalReport {
        var report = RemovalReport()
        for item in items {
            guard safety.allows(item.url, scope: scope) else {
                report.failures.append(.init(id: item.id, reason: "Blocked by the safety check"))
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                report.movedPaths.insert(item.id)
                report.movedBytes += item.bytes
            } catch {
                report.failures.append(.init(id: item.id, reason: error.localizedDescription))
            }
        }
        return report
    }
}
