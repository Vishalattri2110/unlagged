import Foundation

/// Read-only. Nothing in this file changes the disk.
public struct DiskScanner: Sendable {
    public let home: URL
    public let applications: [URL]

    public init(home: URL, applications: [URL]) {
        self.home = home
        self.applications = applications
    }

    public static var standard: DiskScanner {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return DiskScanner(home: home, applications: [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications"),
        ])
    }

    public var safety: SafetyGuard { SafetyGuard(home: home, applications: applications) }

    // MARK: Clutter

    public func scanClutter() -> [ClutterGroup] {
        let groups = [
            ClutterGroup(
                id: "caches", title: "App caches",
                detail: "Temporary files that apps recreate when they need them.",
                symbol: "shippingbox", selectedByDefault: true,
                items: contents(of: "Library/Caches")),
            ClutterGroup(
                id: "logs", title: "Logs",
                detail: "Activity records and crash details from your apps.",
                symbol: "text.alignleft", selectedByDefault: true,
                items: contents(of: "Library/Logs")),
            ClutterGroup(
                id: "xcode", title: "Xcode build data",
                detail: "Rebuilt the next time you open and build each project.",
                symbol: "hammer", selectedByDefault: true,
                items: contents(of: "Library/Developer/Xcode/DerivedData")),
            ClutterGroup(
                id: "packages", title: "Package caches",
                detail: "Gradle and npm downloads. Your next build fetches them again.",
                symbol: "cube", selectedByDefault: false,
                items: [".gradle/caches", ".npm/_cacache"].compactMap(item(at:))),
            ClutterGroup(
                id: "devices", title: "iOS device support",
                detail: "Debugging files for iPhones you have connected.",
                symbol: "iphone", selectedByDefault: false,
                items: contents(of: "Library/Developer/Xcode/iOS DeviceSupport")),
            ClutterGroup(
                id: "tools", title: "Command-line tool caches",
                detail: "Can include large downloads such as AI models. Check before removing.",
                symbol: "terminal", selectedByDefault: false,
                items: contents(of: ".cache")),
        ]
        return (groups + [
            ClutterGroup(
                id: "models", title: "Local AI models",
                detail: "Models downloaded by Ollama or LM Studio. You'd have to download them again.",
                symbol: "cpu", selectedByDefault: false,
                items: [".ollama/models", ".lmstudio/models"].compactMap(item(at:))),
            ClutterGroup(
                id: "archives", title: "Xcode archives",
                detail: "Finished builds of your apps. Keep any you've released or may resubmit.",
                symbol: "archivebox", selectedByDefault: false,
                items: contents(of: "Library/Developer/Xcode/Archives")),
            ClutterGroup(
                id: "backups", title: "iPhone and iPad backups",
                detail: "May be the only copy of a device's data. Check before removing.",
                symbol: "ipad.and.iphone", selectedByDefault: false,
                items: contents(of: "Library/Application Support/MobileSync/Backup")
                    .map(describeBackup)),
        ]).filter { !$0.items.isEmpty }
    }

    /// Backup folders have code names, so read the device name from inside.
    private func describeBackup(_ item: CleanItem) -> CleanItem {
        let file = item.url.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: file),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let info = raw as? [String: Any]
        else { return item }
        let date = info["Last Backup Date"] as? Date
        let when = date.map { ", " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
        let name = info["Device Name"] as? String ?? "Unknown device"
        return CleanItem(url: item.url, bytes: item.bytes, modified: date, note: name + when)
    }

    private func contents(of relativePath: String) -> [CleanItem] {
        let folder = home.appendingPathComponent(relativePath)
        let guardrail = safety
        return children(of: folder)
            .filter { guardrail.allows($0, scope: .clutter) }
            .map { CleanItem(url: $0, bytes: Self.size(of: $0)) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    private func item(at relativePath: String) -> CleanItem? {
        let url = home.appendingPathComponent(relativePath)
        guard safety.allows(url, scope: .clutter) else { return nil }
        let bytes = Self.size(of: url)
        return bytes > 0 ? CleanItem(url: url, bytes: bytes, note: relativePath) : nil
    }

    // MARK: Large files

    public func scanLargeFiles(minimumBytes: Int64, within chosen: URL? = nil) -> [CleanItem] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .totalFileAllocatedSizeKey, .contentModificationDateKey,
        ]
        let guardrail = safety
        var found: [CleanItem] = []

        for folder in searchRoots(chosen) {
            let name = folder.lastPathComponent
            if name.hasPrefix(".") || name == "Library" || name == "Applications" { continue }
            guard let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }

            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.isRegularFile == true,
                      let size = values.totalFileAllocatedSize, Int64(size) >= minimumBytes,
                      guardrail.allows(url, scope: .largeFiles)
                else { continue }
                found.append(CleanItem(
                    url: url, bytes: Int64(size), modified: values.contentModificationDate))
            }
        }
        return found.sorted { $0.bytes > $1.bytes }
    }

    // MARK: Apps

    public func installedApps() -> [InstalledApp] {
        applications
            .flatMap(children(of:))
            .filter { $0.pathExtension == "app" }
            .compactMap { url -> InstalledApp? in
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                      !id.hasPrefix("com.apple.")
                else { return nil }
                let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                return InstalledApp(
                    url: url, name: url.deletingPathExtension().lastPathComponent,
                    bundleID: id, version: version as? String ?? "")
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The app itself, then any data stored under its exact identifier or name.
    public func pieces(of app: InstalledApp) -> [CleanItem] {
        let scope = SafetyGuard.Scope.uninstall(bundleID: app.bundleID, appName: app.name)
        let guardrail = safety
        var result: [CleanItem] = []
        if guardrail.allows(app.url, scope: scope) {
            result.append(CleanItem(url: app.url, bytes: Self.size(of: app.url), note: "Application"))
        }
        for root in SafetyGuard.leftoverRoots {
            for url in children(of: home.appendingPathComponent(root))
            where guardrail.allows(url, scope: scope) {
                result.append(CleanItem(url: url, bytes: Self.size(of: url), note: root))
            }
        }
        return result
    }

    // MARK: Helpers

    func searchRoots(_ chosen: URL?) -> [URL] { chosen.map { [$0] } ?? children(of: home) }

    /// Unlagged only offers to remove personal files kept inside the home folder.
    public func isInsideHome(_ folder: URL) -> Bool {
        let root = SafetyGuard.canonical(home) + "/"
        let path = SafetyGuard.canonical(folder)
        return path.hasPrefix(root) && path != root + "Library"
            && !path.hasPrefix(root + "Library/")
    }

    func children(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// Space actually used on disk. Symbolic links are not followed.
    public static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
        ]
        guard let top = try? url.resourceValues(forKeys: keys), top.isSymbolicLink != true
        else { return 0 }
        if top.isDirectory != true { return Int64(top.totalFileAllocatedSize ?? 0) }

        guard let walker = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [],
            errorHandler: { _, _ in true })
        else { return 0 }
        var total: Int64 = 0
        for case let child as URL in walker {
            guard let values = try? child.resourceValues(forKeys: keys),
                  values.isDirectory != true
            else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
