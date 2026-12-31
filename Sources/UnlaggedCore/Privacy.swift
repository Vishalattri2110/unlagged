import Foundation
import SQLite3

// MARK: Browser data

public struct BrowserData: Identifiable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case history = "History", cookies = "Cookies", recent = "Recent items"
    }

    public let browser: String
    public let bundleID: String
    public let kind: Kind
    public let files: [CleanItem]
    public var id: String { "\(bundleID) \(kind.rawValue)" }

    public init(browser: String, bundleID: String, kind: Kind, files: [CleanItem]) {
        self.browser = browser
        self.bundleID = bundleID
        self.kind = kind
        self.files = files
    }

    public var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
}

/// Exact files that hold history or cookies. Bookmarks, passwords and settings
/// live in other files, which are never listed here.
enum BrowserFiles {
    static let chromium: [(name: String, bundleID: String, folder: String)] = [
        ("Google Chrome", "com.google.Chrome", "Google/Chrome"),
        ("Microsoft Edge", "com.microsoft.edgemac", "Microsoft Edge"),
        ("Brave", "com.brave.Browser", "BraveSoftware/Brave-Browser"),
        ("Vivaldi", "com.vivaldi.Vivaldi", "Vivaldi"),
        ("Chromium", "org.chromium.Chromium", "Chromium"),
        ("Arc", "company.thebrowser.Browser", "Arc/User Data"),
    ]
    static let firefoxProfiles = "Library/Application Support/Firefox/Profiles"

    static let safari: [BrowserData.Kind: [String]] = [
        .history: ["History.db", "History.db-wal", "History.db-shm"]
            .map { "Library/Safari/\($0)" },
        .cookies: [
            "Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies",
        ],
    ]
    static let chromiumFiles: [BrowserData.Kind: [String]] = [
        .history: ["History", "History-journal"],
        .cookies: ["Cookies", "Cookies-journal", "Network/Cookies", "Network/Cookies-journal"],
    ]
    /// Firefox keeps history in the same file as bookmarks, so only cookies are offered.
    static let firefoxFiles = ["cookies.sqlite", "cookies.sqlite-wal", "cookies.sqlite-shm"]

    static func isProfile(_ name: String) -> Bool {
        name == "Default" || (name.hasPrefix("Profile ") && Int(name.dropFirst(8)) != nil)
    }

    /// `path` is relative to the home folder.
    static func contains(_ path: String) -> Bool {
        if safari.values.contains(where: { $0.contains(path) }) { return true }
        func split(_ root: String) -> (profile: String, file: String)? {
            guard path.hasPrefix(root + "/") else { return nil }
            let rest = path.dropFirst(root.count + 1).split(separator: "/", maxSplits: 1)
            return rest.count == 2 ? (String(rest[0]), String(rest[1])) : nil
        }
        if let found = split(firefoxProfiles) { return firefoxFiles.contains(found.file) }
        return chromium.contains { browser in
            guard let found = split("Library/Application Support/\(browser.folder)"),
                  isProfile(found.profile)
            else { return false }
            return chromiumFiles.values.contains { $0.contains(found.file) }
        }
    }
}

/// The lists behind "Open Recent" and the Apple menu. Finder's favorites sit in
/// the same folder and are never touched.
enum RecentItems {
    static let folder = "Library/Application Support/com.apple.sharedfilelist"
    static let perApp = "com.apple.LSSharedFileList.ApplicationRecentDocuments"
    private static let names = ["RecentApplications", "RecentDocuments", "RecentServers", "RecentHosts"]
        .map { "com.apple.LSSharedFileList.\($0)" }

    static func contains(_ path: String) -> Bool {
        guard path.hasPrefix(folder + "/") else { return false }
        let parts = path.dropFirst(folder.count + 1).split(separator: "/").map(String.init)
        guard let file = parts.last, (file as NSString).pathExtension.hasPrefix("sfl")
        else { return false }
        if parts.count == 1 { return names.contains((file as NSString).deletingPathExtension) }
        return parts.count == 2 && parts[0] == perApp
    }
}

extension DiskScanner {
    public func scanBrowsers() -> [BrowserData] {
        let guardrail = safety
        func data(
            _ name: String, _ bundleID: String, _ kind: BrowserData.Kind, _ urls: [URL]
        ) -> BrowserData? {
            let files = urls
                .filter { guardrail.allows($0, scope: .privacy) }
                .map { CleanItem(url: $0, bytes: Self.size(of: $0)) }
                .filter { $0.bytes > 0 }
            return files.isEmpty
                ? nil : BrowserData(browser: name, bundleID: bundleID, kind: kind, files: files)
        }

        var found: [BrowserData?] = []
        for kind in [BrowserData.Kind.history, .cookies] {
            found.append(data("Safari", "com.apple.Safari", kind,
                              (BrowserFiles.safari[kind] ?? []).map(home.appendingPathComponent)))
        }
        for browser in BrowserFiles.chromium {
            let root = home.appendingPathComponent("Library/Application Support/\(browser.folder)")
            let profiles = children(of: root)
                .filter { BrowserFiles.isProfile($0.lastPathComponent) }
            for kind in [BrowserData.Kind.history, .cookies] {
                let names = BrowserFiles.chromiumFiles[kind] ?? []
                found.append(data(browser.name, browser.bundleID, kind, profiles.flatMap { profile in
                    names.map { profile.appendingPathComponent($0) }
                }))
            }
        }
        let profiles = children(of: home.appendingPathComponent(BrowserFiles.firefoxProfiles))
        found.append(data("Firefox", "org.mozilla.firefox", .cookies, profiles.flatMap { profile in
            BrowserFiles.firefoxFiles.map { profile.appendingPathComponent($0) }
        }))
        let lists = home.appendingPathComponent(RecentItems.folder)
        found.append(data(
            "Menus", "unlagged.recent-items", .recent,
            children(of: lists) + children(of: lists.appendingPathComponent(RecentItems.perApp))))
        return found.compactMap { $0 }
    }
}

// MARK: App permissions

public struct PermissionGroup: Identifiable, Sendable {
    public let title: String
    public let symbol: String
    /// Name of the matching page in System Settings.
    public let settingsPage: String
    /// Identifiers or paths of programs that are allowed.
    public let allowed: [String]
    public var id: String { settingsPage }
}

/// Reads the list macOS keeps of what you've allowed. Never writes to it.
public enum PermissionReader {
    static let services: [(key: String, title: String, symbol: String, page: String)] = [
        ("kTCCServiceCamera", "Camera", "camera", "Privacy_Camera"),
        ("kTCCServiceMicrophone", "Microphone", "mic", "Privacy_Microphone"),
        ("kTCCServiceScreenCapture", "Screen recording", "rectangle.dashed.badge.record",
         "Privacy_ScreenCapture"),
        ("kTCCServiceAccessibility", "Accessibility control", "accessibility",
         "Privacy_Accessibility"),
        ("kTCCServiceListenEvent", "Keyboard monitoring", "keyboard", "Privacy_ListenEvent"),
        ("kTCCServiceSystemPolicyAllFiles", "Full disk access", "internaldrive",
         "Privacy_AllFiles"),
        ("kTCCServiceAddressBook", "Contacts", "person.crop.circle", "Privacy_Contacts"),
        ("kTCCServiceCalendar", "Calendars", "calendar", "Privacy_Calendars"),
        ("kTCCServicePhotos", "Photos", "photo", "Privacy_Photos"),
    ]

    /// Nil when Unlagged doesn't have Full Disk Access, which macOS requires.
    public static func load(home: URL) -> [PermissionGroup]? {
        let path = "Library/Application Support/com.apple.TCC/TCC.db"
        return load(databases: [
            home.appendingPathComponent(path), URL(fileURLWithPath: "/" + path),
        ])
    }

    static func load(databases: [URL]) -> [PermissionGroup]? {
        let tables = databases.compactMap(read)
        guard !tables.isEmpty else { return nil }
        return services.map { service in
            let clients = tables.flatMap { $0.filter { $0.service == service.key }.map(\.client) }
            return PermissionGroup(
                title: service.title, symbol: service.symbol, settingsPage: service.page,
                allowed: Set(clients).sorted())
        }
    }

    private static func read(_ url: URL) -> [(service: String, client: String)]? {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
        else { return nil }
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        // 2 is allowed, 3 is allowed in part, such as chosen photos only.
        let text = "SELECT service, client FROM access WHERE auth_value IN (2, 3)"
        guard sqlite3_prepare_v2(database, text, -1, &query, nil) == SQLITE_OK else { return nil }
        var rows: [(service: String, client: String)] = []
        while sqlite3_step(query) == SQLITE_ROW {
            guard let service = sqlite3_column_text(query, 0),
                  let client = sqlite3_column_text(query, 1)
            else { continue }
            rows.append((String(cString: service), String(cString: client)))
        }
        return rows
    }
}
