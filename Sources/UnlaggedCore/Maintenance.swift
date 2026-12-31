import CoreServices
import Foundation

public struct MaintenanceTask: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let symbol: String
    public let needsAdministrator: Bool
    /// Shown before running when the task has a lasting effect.
    public let warning: String?
    let commands: [[String]]

    public static let all = [
        MaintenanceTask(
            id: "dns", title: "Clear the DNS cache",
            detail: "Helps when a website has moved and your Mac still looks in the old place.",
            symbol: "network", needsAdministrator: true, warning: nil,
            commands: [
                ["/usr/bin/dscacheutil", "-flushcache"],
                ["/usr/bin/killall", "-HUP", "mDNSResponder"],
            ]),
        MaintenanceTask(
            id: "spotlight", title: "Rebuild the Spotlight index",
            detail: "Helps when search misses files that you know are there.",
            symbol: "magnifyingglass", needsAdministrator: true,
            warning: "Search will be incomplete and your Mac may feel slower for a few hours.",
            commands: [["/usr/bin/mdutil", "-E", "/"]]),
        MaintenanceTask(
            id: "quicklook", title: "Reset Quick Look previews",
            detail: "Helps when previews are blank or out of date.",
            symbol: "eye", needsAdministrator: false, warning: nil,
            commands: [["/usr/bin/qlmanage", "-r", "cache"], ["/usr/bin/qlmanage", "-r"]]),
        MaintenanceTask(
            id: "snapshots", title: "Trim Time Machine snapshots",
            detail: "Frees space held by backups stored on this Mac. Backups on other disks stay.",
            symbol: "clock.arrow.circlepath", needsAdministrator: true,
            warning: "The snapshots removed can't be recovered. "
                + "You won't be able to restore files from them.",
            commands: [["/usr/bin/tmutil", "thinlocalsnapshots", "/", "20000000000", "4"]]),
        MaintenanceTask(
            id: "memory", title: "Clear the disk cache in memory",
            detail: "macOS manages memory well by itself, so this rarely speeds things up.",
            symbol: "memorychip", needsAdministrator: true, warning: nil,
            commands: [["/usr/sbin/purge"]]),
    ]

    /// macOS shows its own password window for administrator tasks.
    /// Unlagged never sees or stores the password.
    public func run() -> Bool {
        if needsAdministrator {
            return Tool.run("/usr/bin/osascript", ["-e", administratorScript]) != nil
        }
        return commands.allSatisfy { Tool.run($0[0], Array($0.dropFirst())) != nil }
    }

    var administratorScript: String {
        let line = commands.map { $0.joined(separator: " ") }.joined(separator: " && ")
        return "do shell script \"\(line)\" with administrator privileges"
    }
}

public enum TrashBin {
    /// Nil when macOS won't let Unlagged look inside.
    public static func size(home: URL) -> Int64? {
        let folder = home.appendingPathComponent(".Trash")
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
        else { return nil }
        return DiskScanner.size(of: folder)
    }

    /// Asks Finder, so Trash folders on external disks are emptied as well.
    public static func empty() -> Bool {
        Tool.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"]) != nil
    }
}

extension InstalledApp {
    /// The date Spotlight last saw this app opened, if it has one.
    public var lastOpened: Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
