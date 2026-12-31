import Foundation

public struct CloudReport: Codable, Sendable {
    /// Files stored both here and in the cloud, so the local copy can go.
    public var files: [CleanItem] = []
    /// Folders kept by other services. Unlagged only measures these.
    public var otherServices: [CleanItem] = []
    public init() {}
}

extension DiskScanner {
    static let iCloudDrive = "Library/Mobile Documents/com~apple~CloudDocs"

    public func scanCloud(minimumBytes: Int64 = 10_000_000) -> CloudReport {
        var report = CloudReport()
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .totalFileAllocatedSizeKey, .contentModificationDateKey,
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey,
            .ubiquitousItemDownloadingStatusKey,
        ]
        for root in cloudRoots {
            guard let walker = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true })
            else { continue }
            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true,
                      let used = values.totalFileAllocatedSize, Int64(used) >= minimumBytes,
                      Self.isSafelyInCloud(values)
                else { continue }
                report.files.append(CleanItem(
                    url: url, bytes: Int64(used), modified: values.contentModificationDate))
            }
        }
        report.files.sort { $0.bytes > $1.bytes }
        report.otherServices = children(of: home.appendingPathComponent("Library/CloudStorage"))
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .map { CleanItem(url: $0, bytes: Self.size(of: $0)) }
            .filter { $0.bytes > 0 }
        return report
    }

    static let otherClouds = "Library/CloudStorage"

    /// iCloud Drive, then each folder kept by services such as Google Drive or Dropbox.
    private var cloudRoots: [URL] {
        [home.appendingPathComponent(Self.iCloudDrive)]
            + children(of: home.appendingPathComponent(Self.otherClouds))
            .filter { !$0.lastPathComponent.hasPrefix(".") }
    }

    private static func isSafelyInCloud(_ values: URLResourceValues) -> Bool {
        values.isUbiquitousItem == true && values.ubiquitousItemIsUploaded == true
            && values.ubiquitousItemDownloadingStatus == .current
    }

    /// Removes local copies only. Each file stays in iCloud and downloads again when opened.
    public func removeLocalCopies(_ items: [CleanItem]) -> RemovalReport {
        var report = RemovalReport()
        let roots = [Self.iCloudDrive, Self.otherClouds].map {
            SafetyGuard.canonical(home) + "/" + $0 + "/"
        }
        for item in items {
            // Ask again: the file may have changed since the scan.
            let fresh = URL(fileURLWithPath: item.url.path)
            let values = try? fresh.resourceValues(forKeys: [
                .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey,
                .ubiquitousItemDownloadingStatusKey,
            ])
            guard roots.contains(where: SafetyGuard.canonical(fresh).hasPrefix), let values,
                  Self.isSafelyInCloud(values)
            else {
                report.failures.append(.init(id: item.id, reason: "Not confirmed as fully uploaded"))
                continue
            }
            do {
                try FileManager.default.evictUbiquitousItem(at: fresh)
                report.movedPaths.insert(item.id)
                report.movedBytes += item.bytes
            } catch {
                report.failures.append(.init(id: item.id, reason: error.localizedDescription))
            }
        }
        return report
    }
}
