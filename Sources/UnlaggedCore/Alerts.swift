import Foundation

public struct ExternalDisk: Identifiable, Sendable {
    public let name: String
    public let total: Int64
    public let free: Int64
    public var id: String { name }

    public init(name: String, total: Int64, free: Int64) {
        self.name = name
        self.total = total
        self.free = free
    }

    public static func connected() -> [ExternalDisk] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeIsInternalKey, .volumeIsLocalKey, .volumeIsReadOnlyKey,
        ]
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        return volumes.compactMap { url in
            guard url.path.hasPrefix("/Volumes/"),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.volumeIsInternal != true, values.volumeIsLocal == true,
                  // Opened disk images are read-only and always look full.
                  values.volumeIsReadOnly != true,
                  let total = values.volumeTotalCapacity, total > 0,
                  let free = values.volumeAvailableCapacity
            else { return nil }
            return ExternalDisk(
                name: values.volumeName ?? url.lastPathComponent,
                total: Int64(total), free: Int64(free))
        }
    }
}

public struct HelperAlert: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let body: String

    public init(id: String, title: String, body: String) {
        self.id = id
        self.title = title
        self.body = body
    }

    public static func find(
        pressure: MemoryPressure, trash: Int64?, devices: [ConnectedDevice], disks: [ExternalDisk]
    ) -> [HelperAlert] {
        var found: [HelperAlert] = []
        if pressure == .critical {
            found.append(HelperAlert(
                id: "memory", title: "Memory has nearly run out",
                body: "Quit apps you aren't using. Unlagged's Monitor shows the busiest ones."))
        }
        if let trash, trash > 5_000_000_000 {
            let size = ByteCountFormatter.string(fromByteCount: trash, countStyle: .file)
            found.append(HelperAlert(
                id: "trash", title: "The Trash holds \(size)",
                body: "Empty it to get the space back."))
        }
        for device in devices {
            guard let text = device.battery, let percent = Int(text.filter(\.isNumber)),
                  percent <= 15
            else { continue }
            found.append(HelperAlert(
                id: "device \(device.id)", title: "\(device.name) is low on battery",
                body: "\(percent)% left."))
        }
        for disk in disks where Double(disk.free) / Double(max(disk.total, 1)) < 0.05 {
            let size = ByteCountFormatter.string(fromByteCount: disk.free, countStyle: .file)
            found.append(HelperAlert(
                id: "disk \(disk.name)", title: "\(disk.name) is nearly full", body: "\(size) left."))
        }
        return found
    }
}
