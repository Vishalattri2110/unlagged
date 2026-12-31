import Foundation

/// The last check before anything is moved. Scanners decide what to show;
/// this decides, independently, what may be touched.
public struct SafetyGuard: Sendable {
    public enum Scope: Sendable {
        case clutter
        case largeFiles
        case uninstall(bundleID: String, appName: String)
        case downloads
        case leftovers
        case backgroundItems
        case developer
        case privacy
    }

    /// Folders whose contents may be cleaned. The folders themselves may not.
    public static let clutterRoots = [
        "Library/Caches",
        "Library/Logs",
        "Library/Developer/Xcode/DerivedData",
        "Library/Developer/Xcode/iOS DeviceSupport",
        "Library/Developer/Xcode/Archives",
        "Library/Application Support/MobileSync/Backup",
        ".gradle",
        ".npm",
        ".cache",
        ".ollama",
        ".lmstudio",
    ]

    /// Inside these tool folders only the named child is disposable. The rest is settings.
    static let onlyAllowedChild = [
        ".gradle": "caches", ".npm": "_cacache", ".ollama": "models", ".lmstudio": "models",
    ]

    /// Places an app keeps per-user data, searched by the uninstaller.
    public static let leftoverRoots = [
        "Library/Application Support",
        "Library/Caches",
        "Library/Containers",
        "Library/HTTPStorages",
        "Library/Logs",
        "Library/Preferences",
        "Library/Saved Application State",
        "Library/WebKit",
    ]

    static let mailDownloads = "Library/Containers/com.apple.mail/Data/Library/Mail Downloads"
    static let launchAgents = "Library/LaunchAgents"

    /// Where the leftovers scan looks. Preferences are left out: they are tiny.
    static let orphanRoots = [
        "Library/Application Support",
        "Library/Caches",
        "Library/HTTPStorages",
        "Library/Saved Application State",
        "Library/WebKit",
    ]

    /// Shared downloads that build tools fetch again. Matched exactly.
    static let developerCaches = [
        ".gradle/caches",
        ".npm/_cacache",
        "Library/Caches/CocoaPods",
        "Library/Caches/Homebrew",
        "Library/Caches/Yarn",
        "Library/Caches/pip",
        "Library/Caches/org.swift.swiftpm",
        "Library/Developer/Xcode/DerivedData",
    ]

    let home: String
    let applications: [String]

    public init(home: URL, applications: [URL]) {
        self.home = Self.canonical(home)
        self.applications = applications.map(Self.canonical)
    }

    public func allows(_ url: URL, scope: Scope) -> Bool {
        let path = Self.canonical(url)
        switch scope {
        case .clutter:
            return Self.clutterRoots.contains { root in
                guard let inside = relative(path, to: "\(home)/\(root)") else { return false }
                if let only = Self.onlyAllowedChild[root] { return inside == only }
                return !inside.hasPrefix("com.apple.")
            }

        case .largeFiles:
            guard let inside = relative(path, to: home) else { return false }
            let parts = inside.split(separator: "/")
            guard parts.count >= 2, parts[0] != "Library" else { return false }
            return !parts.contains { $0.hasPrefix(".") || Self.isPhotoLibrary(String($0)) }

        case let .uninstall(bundleID, appName):
            guard !bundleID.isEmpty, !bundleID.hasPrefix("com.apple.") else { return false }
            if path.hasSuffix(".app") {
                return applications.contains { relative(path, to: $0) != nil }
            }
            let names = [
                bundleID, "\(bundleID).plist", "\(bundleID).savedState",
                "\(bundleID).binarycookies",
            ]
            return Self.leftoverRoots.contains { root in
                // Must be a direct child with an exact name, never a fuzzy match.
                guard let inside = relative(path, to: "\(home)/\(root)") else { return false }
                return names.contains(inside)
                    || (root == "Library/Application Support" && !appName.isEmpty && inside == appName)
            }

        case .downloads:
            return ["Downloads", Self.mailDownloads].contains { root in
                guard let name = directChild(path, of: root) else { return false }
                return !name.hasPrefix(".")
            }

        case .leftovers:
            return Self.orphanRoots.contains { root in
                guard let name = directChild(path, of: root) else { return false }
                let identifier = Self.identifier(fromFileName: name)
                return identifier.split(separator: ".").count >= 3
                    && !identifier.contains(" ")
                    && !identifier.hasPrefix(".")
                    && !identifier.lowercased().hasPrefix("com.apple.")
            }

        case .backgroundItems:
            guard let name = directChild(path, of: Self.launchAgents) else { return false }
            return name.hasSuffix(".plist") && !name.hasPrefix("com.apple.")

        case .privacy:
            guard let inside = relative(path, to: home) else { return false }
            return BrowserFiles.contains(inside) || RecentItems.contains(inside)

        case .developer:
            guard let inside = relative(path, to: home) else { return false }
            if Self.developerCaches.contains(inside) { return true }
            let parts = inside.split(separator: "/").map(String.init)
            // The build folder itself may be hidden. The folders above it may not.
            guard let name = parts.last, parts.count >= 2, parts[0] != "Library",
                  !parts.dropLast().contains(where: { $0.hasPrefix(".") })
            else { return false }
            return BuildRule.matches(name: name, inside: String(path.dropLast(name.count + 1)))
        }
    }

    /// Photo apps track every file in these. Removing one directly can damage the library.
    static func isPhotoLibrary(_ name: String) -> Bool {
        [".photoslibrary", ".photolibrary", ".migratedphotolibrary", ".aplibrary", ".lrlibrary"]
            .contains { name.lowercased().hasSuffix($0) }
    }

    /// "com.example.app.savedState" and similar, reduced to "com.example.app".
    static func identifier(fromFileName name: String) -> String {
        for suffix in [".savedState", ".binarycookies"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    private func directChild(_ path: String, of root: String) -> String? {
        guard let inside = relative(path, to: "\(home)/\(root)"), !inside.contains("/")
        else { return nil }
        return inside
    }

    /// Resolves links in the parent folder but not the item itself, so a link
    /// is judged by where it sits and trashing it never affects its target.
    static func canonical(_ url: URL) -> String {
        let clean = url.standardizedFileURL
        let parent = clean.deletingLastPathComponent().resolvingSymlinksInPath().path
        let base = parent == "/" ? "" : parent
        return "\(base)/\(clean.lastPathComponent)"
    }

    private func relative(_ path: String, to root: String) -> String? {
        let prefix = root + "/"
        guard path.hasPrefix(prefix), path.count > prefix.count else { return nil }
        return String(path.dropFirst(prefix.count))
    }
}
