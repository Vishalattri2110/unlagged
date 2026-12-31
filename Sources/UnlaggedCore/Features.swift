import AppKit
import CryptoKit
import Foundation

// MARK: Duplicates

public struct DuplicateGroup: Identifiable, Codable, Sendable {
    public let id: String
    /// Oldest first, so the likely original is at the top.
    public let copies: [CleanItem]

    public init(id: String, copies: [CleanItem]) {
        self.id = id
        self.copies = copies
    }

    /// Space held by every copy after the first.
    public var extraBytes: Int64 { copies.dropFirst().reduce(0) { $0 + $1.bytes } }

    /// Ticked copies, or nothing at all if that would leave no copy behind.
    public func removable(selected: Set<String>) -> [CleanItem] {
        let keepers = copies.filter { !selected.contains($0.id) }
        guard keepers.contains(where: { FileManager.default.fileExists(atPath: $0.url.path) })
        else { return [] }
        return copies.filter { selected.contains($0.id) }
    }
}

extension DiskScanner {
    static let projectMarkers = [
        ".git", "package.json", "Package.swift", "pubspec.yaml", "Cargo.toml",
        "composer.json", "build.gradle", "build.gradle.kts", "Podfile", "go.mod",
        "requirements.txt", "pyproject.toml", "pyvenv.cfg",
    ]

    /// Code projects repeat files on purpose, so the duplicate finder skips them.
    static func isProject(_ folder: URL) -> Bool {
        if ["site-packages", "node_modules"].contains(folder.lastPathComponent) { return true }
        return projectMarkers.contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    public func scanDuplicates(
        minimumBytes: Int64 = 1_000_000, within chosen: URL? = nil
    ) -> [DuplicateGroup] {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey,
            .contentModificationDateKey, .fileResourceIdentifierKey,
        ]
        let guardrail = safety
        var bySize: [Int: [CleanItem]] = [:]
        var seenFiles = Set<AnyHashable>()

        for folder in searchRoots(chosen) {
            let name = folder.lastPathComponent
            if name.hasPrefix(".") || name == "Library" || name == "Applications" { continue }
            if Self.isProject(folder) { continue }
            guard let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }

            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isDirectory == true {
                    if Self.isProject(url) { walker.skipDescendants() }
                    continue
                }
                guard values.isRegularFile == true, let size = values.fileSize,
                      Int64(size) >= minimumBytes,
                      // Zero space used means the file is only in the cloud.
                      let used = values.totalFileAllocatedSize, used > 0,
                      guardrail.allows(url, scope: .largeFiles)
                else { continue }
                // Two names for one file on disk are not duplicates.
                if let identifier = values.fileResourceIdentifier as? NSObject,
                   !seenFiles.insert(AnyHashable(identifier)).inserted { continue }
                bySize[size, default: []].append(CleanItem(
                    url: url, bytes: Int64(used), modified: values.contentModificationDate))
            }
        }

        var groups: [DuplicateGroup] = []
        for sameSize in bySize.values where sameSize.count > 1 {
            for sameStart in Self.group(sameSize, readingAtMost: 65_536).values
            where sameStart.count > 1 {
                for (digest, copies) in Self.group(sameStart, readingAtMost: nil)
                where copies.count > 1 {
                    groups.append(DuplicateGroup(id: digest, copies: copies.sorted {
                        ($0.modified ?? .distantFuture) < ($1.modified ?? .distantFuture)
                    }))
                }
            }
        }
        return groups.sorted { $0.extraBytes > $1.extraBytes }
    }

    private static func group(
        _ items: [CleanItem], readingAtMost limit: Int?
    ) -> [String: [CleanItem]] {
        var result: [String: [CleanItem]] = [:]
        for item in items {
            guard let digest = digest(of: item.url, limit: limit) else { continue }
            result[digest, default: []].append(item)
        }
        return result
    }

    private static func digest(of url: URL, limit: Int?) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            if let limit {
                hasher.update(data: try handle.read(upToCount: limit) ?? Data())
            } else {
                var reading = true
                while reading {
                    try autoreleasepool {
                        let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
                        if chunk.isEmpty { reading = false } else { hasher.update(data: chunk) }
                    }
                }
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: Space map

public struct SpaceEntry: Identifiable, Codable, Sendable {
    public let url: URL
    public let bytes: Int64
    public let canOpen: Bool
    public var id: String { url.path }
    public var name: String { url.lastPathComponent }
}

extension DiskScanner {
    /// Measures each direct child of a folder, largest first.
    public func measure(_ folder: URL) -> [SpaceEntry] {
        children(of: folder).compactMap { url in
            let bytes = Self.size(of: url)
            guard bytes > 0 else { return nil }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return SpaceEntry(
                url: url, bytes: bytes,
                canOpen: values?.isDirectory == true && values?.isPackage != true)
        }
        .sorted { $0.bytes > $1.bytes }
    }
}

// MARK: Downloads

extension DiskScanner {
    static let installerTypes: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
    static let partialTypes: Set<String> = ["crdownload", "part", "partial", "download", "opdownload"]

    public func scanDownloads(olderThanDays days: Int = 30, now: Date = Date()) -> [ClutterGroup] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let guardrail = safety
        var installers: [CleanItem] = []
        var old: [CleanItem] = []
        var partial: [CleanItem] = []

        for url in children(of: home.appendingPathComponent("Downloads"))
        where guardrail.allows(url, scope: .downloads) {
            let values = try? url.resourceValues(
                forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            let date = values?.addedToDirectoryDate ?? values?.contentModificationDate
            if Self.partialTypes.contains(url.pathExtension.lowercased()) {
                // Leave a day in case the download is still going.
                let changed = values?.contentModificationDate ?? now
                let bytes = Self.size(of: url)
                if now.timeIntervalSince(changed) > 86_400, bytes > 0 {
                    partial.append(CleanItem(url: url, bytes: bytes, modified: changed))
                }
                continue
            }
            let isInstaller = Self.installerTypes.contains(url.pathExtension.lowercased())
            guard isInstaller || (date ?? now) < cutoff else { continue }
            let item = CleanItem(url: url, bytes: Self.size(of: url), modified: date)
            guard item.bytes > 0 else { continue }
            if isInstaller { installers.append(item) } else { old.append(item) }
        }

        let mail = children(of: home.appendingPathComponent(SafetyGuard.mailDownloads))
            .filter { guardrail.allows($0, scope: .downloads) }
            .map { CleanItem(url: $0, bytes: Self.size(of: $0)) }
            .filter { $0.bytes > 0 }

        return [
            ClutterGroup(
                id: "installers", title: "Installers",
                detail: "Disk images and packages you may have finished with.",
                symbol: "opticaldiscdrive", selectedByDefault: false,
                items: installers.sorted { $0.bytes > $1.bytes }),
            ClutterGroup(
                id: "old", title: "Added over \(days) days ago",
                detail: "Everything else that has been sitting in Downloads.",
                symbol: "clock", selectedByDefault: false,
                items: old.sorted { $0.bytes > $1.bytes }),
            ClutterGroup(
                id: "partial", title: "Unfinished downloads",
                detail: "Pieces of downloads that stopped more than a day ago.",
                symbol: "arrow.down.circle.dotted", selectedByDefault: false,
                items: partial.sorted { $0.bytes > $1.bytes }),
            ClutterGroup(
                id: "mail", title: "Opened Mail attachments",
                detail: "Copies made when you opened an attachment in Mail.",
                symbol: "paperclip", selectedByDefault: false,
                items: mail.sorted { $0.bytes > $1.bytes }),
        ].filter { !$0.items.isEmpty }
    }
}

// MARK: Leftovers

extension DiskScanner {
    /// Whether macOS knows about an app with this identifier. Launch Services
    /// also knows about apps kept outside Applications, so those aren't
    /// mistaken for leftovers.
    public static func isInstalled(_ identifier: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) != nil
    }

    /// Data named after an app identifier when neither that app nor any other
    /// app from the same developer is installed. These are candidates to review.
    /// - Parameter isInstalled: How to ask macOS whether the app is still
    ///   installed. Defaults to Launch Services.
    public func scanLeftovers(
        isInstalled: (String) -> Bool = DiskScanner.isInstalled
    ) -> [CleanItem] {
        let vendors = Set(installedIdentifiers().compactMap(Self.vendor))
        let guardrail = safety
        var found: [CleanItem] = []
        for root in SafetyGuard.orphanRoots {
            for url in children(of: home.appendingPathComponent(root))
            where guardrail.allows(url, scope: .leftovers) {
                let identifier = SafetyGuard.identifier(fromFileName: url.lastPathComponent)
                // Apple's Swift tools keep data here without being an app.
                guard let vendor = Self.vendor(identifier), vendor != "org.swift",
                      !vendors.contains(vendor), !isInstalled(identifier)
                else { continue }
                let bytes = Self.size(of: url)
                if bytes > 0 { found.append(CleanItem(url: url, bytes: bytes, note: root)) }
            }
        }
        return found.sorted { $0.bytes > $1.bytes }
    }

    static func vendor(_ identifier: String) -> String? {
        let parts = identifier.lowercased().split(separator: ".")
        return parts.count >= 2 ? parts.prefix(2).joined(separator: ".") : nil
    }

    /// Looks one folder deep, since suites often install into a subfolder.
    private func installedIdentifiers() -> [String] {
        applications
            .flatMap { root -> [URL] in
                children(of: root).flatMap { url in
                    url.pathExtension == "app" ? [url] : children(of: url)
                }
            }
            .filter { $0.pathExtension == "app" }
            .compactMap { Bundle(url: $0)?.bundleIdentifier }
    }
}

// MARK: Background items

public struct BackgroundItem: Identifiable, Codable, Sendable {
    public let url: URL
    public let label: String
    public let program: String
    public let programMissing: Bool
    /// Items for every user need an administrator, so Unlagged only lists them.
    public let removable: Bool
    public var id: String { url.path }
}

extension DiskScanner {
    public func backgroundItems(
        shared: [URL] = [
            URL(fileURLWithPath: "/Library/LaunchAgents"),
            URL(fileURLWithPath: "/Library/LaunchDaemons"),
        ]
    ) -> [BackgroundItem] {
        let own = home.appendingPathComponent(SafetyGuard.launchAgents)
        return ([own] + shared).flatMap(children(of:))
            .compactMap(backgroundItem(at:))
            .sorted { ($0.removable ? 0 : 1, $0.label) < ($1.removable ? 0 : 1, $1.label) }
    }

    private func backgroundItem(at url: URL) -> BackgroundItem? {
        guard url.pathExtension == "plist", let data = try? Data(contentsOf: url),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let plist = raw as? [String: Any]
        else { return nil }
        let label = plist["Label"] as? String ?? url.deletingPathExtension().lastPathComponent
        let arguments = plist["ProgramArguments"] as? [String]
        let program = plist["Program"] as? String ?? arguments?.first ?? ""
        return BackgroundItem(
            url: url, label: label, program: program,
            programMissing: program.hasPrefix("/")
                && !FileManager.default.fileExists(atPath: program),
            removable: safety.allows(url, scope: .backgroundItems))
    }
}
