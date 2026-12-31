import Foundation
import UnlaggedCore

// The command line side of Unlagged. Read-only: it never moves or removes
// anything. Every scan takes --json so other tools can read the results.

let usage = """
Usage: unlagged-cli <scan> [options]

Scans:
  clutter          App caches, logs, build data and other clutter
  downloads        Old downloads, installers, unfinished downloads, Mail copies
  leftovers        Data left behind by apps that are no longer installed
  large            Large files
  duplicates       Identical files
  photos           Similar photos
  space [PATH]     Size of each item in a folder
  developer        Build folders inside your projects
  cloud            Files kept in iCloud Drive
  apps             Installed apps
  background       Launch agents and daemons
  browsers         Browser history, cookies and recent items
  safety           Apps and background items worth a second look
  virus [PATH]     ClamAV scan of a folder (Downloads by default)
  mail             Mail messages, grouped by sender
  tabs             Open browser tabs
  wifi             Saved Wi-Fi networks

Options:
  --json           Print the result as JSON
  --min BYTES      Minimum size (large, duplicates, photos, cloud)
  --days DAYS      How old a download must be (default 30)
  --folder PATH    Folder to search (large, duplicates, photos, virus)
  --box NAME       Mailbox for mail: inbox, junk or drafts
  --help           Show this help

Exit codes:
  0  the scan finished
  1  virus found something
  2  the scan didn't finish or the command was used wrongly
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("unlagged-cli: \(message)\n".utf8))
    exit(2)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    print(usage)
    exit(2)
}
arguments.removeFirst()

var json = false
var options: [String: String] = [:]
var paths: [String] = []

var position = 0
while position < arguments.count {
    let argument = arguments[position]
    switch argument {
    case "--json":
        json = true
    case "--min", "--days", "--folder", "--box":
        guard position + 1 < arguments.count else { fail("Missing value for \(argument)") }
        options[argument] = arguments[position + 1]
        position += 1
    case "--help", "-h":
        print(usage)
        exit(0)
    default:
        if argument.hasPrefix("-") { fail("Unknown option \(argument)") }
        paths.append(argument)
    }
    position += 1
}

if command == "help" || command == "--help" || command == "-h" {
    print(usage)
    exit(0)
}

/// A size in bytes, or nil when the option wasn't given.
func bytes(_ option: String) -> Int64? {
    guard let text = options[option] else { return nil }
    guard let value = Int64(text), value >= 0 else { fail("\(option) needs a number of bytes") }
    return value
}

/// A number of days, or nil when the option wasn't given.
func days(_ option: String) -> Int? {
    guard let text = options[option] else { return nil }
    guard let value = Int(text), value >= 0 else { fail("\(option) needs a number of days") }
    return value
}

/// The folder named on the command line, if any.
var chosen: URL? {
    guard let text = paths.first ?? options["--folder"] else { return nil }
    return URL(fileURLWithPath: (text as NSString).expandingTildeInPath)
}

let sizeFormatter: ByteCountFormatter = {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter
}()

func size(_ bytes: Int64) -> String { sizeFormatter.string(fromByteCount: bytes) }

func lines(_ list: [String]) -> String { list.isEmpty ? "(nothing found)" : list.joined(separator: "\n") }

func itemLines(_ items: [CleanItem]) -> [String] {
    items.map { "\(size($0.bytes))\t\($0.url.path)" }
}

func groupLines(_ groups: [ClutterGroup]) -> [String] {
    groups.flatMap { group in
        ["\(group.title) (\(group.items.count) items, \(size(group.bytes)))"]
            + itemLines(group.items).map { "  \($0)" }
    }
}

func duplicateLines(_ groups: [DuplicateGroup]) -> [String] {
    groups.flatMap { group in
        ["\(group.copies.count) copies, \(size(group.extraBytes)) can be freed"]
            + itemLines(group.copies).map { "  \($0)" }
    }
}

/// Prints JSON with --json, and the readable form otherwise.
func emit<T: Encodable>(_ value: T, text: String) {
    guard json else {
        print(text)
        return
    }
    guard let encoded = JSONOutput.string(value) else { fail("Could not encode the result as JSON") }
    print(encoded)
}

/// What ClamAV said, in a shape JSON can carry.
struct VirusReport: Encodable {
    let folder: String
    let result: String
    let files: [String]
    let exitCode: Int32

    init(folder: String, outcome: VirusScanner.Outcome) {
        self.folder = folder
        exitCode = outcome.exitCode
        switch outcome {
        case .clean:
            result = "clean"
            files = []
        case .found(let names):
            result = "found"
            files = names
        case .failed:
            result = "failed"
            files = []
        }
    }

    var text: String {
        switch result {
        case "clean": return "ClamAV found nothing it recognizes in \(folder)."
        case "found":
            return "ClamAV flagged \(files.count). Don't open these files.\n" + files.joined(separator: "\n")
        default: return "The scan didn't finish. ClamAV may need its definitions: run freshclam."
        }
    }
}

let scanner = DiskScanner.standard
let minimum = bytes("--min")

switch command {
case "clutter":
    let groups = scanner.scanClutter()
    emit(groups, text: lines(groupLines(groups)))

case "downloads":
    let olderThanDays = days("--days") ?? 30
    let groups = scanner.scanDownloads(olderThanDays: olderThanDays)
    emit(groups, text: lines(groupLines(groups)))

case "leftovers":
    let items = scanner.scanLeftovers()
    emit(items, text: lines(itemLines(items)))

case "large":
    let items = scanner.scanLargeFiles(minimumBytes: minimum ?? 250_000_000, within: chosen)
    emit(items, text: lines(itemLines(items)))

case "duplicates":
    let groups = scanner.scanDuplicates(minimumBytes: minimum ?? 1_000_000, within: chosen)
    emit(groups, text: lines(duplicateLines(groups)))

case "photos":
    let groups = scanner.scanSimilarPhotos(minimumBytes: minimum ?? 50_000, within: chosen)
    emit(groups, text: lines(duplicateLines(groups)))

case "space":
    let entries = scanner.measure(chosen ?? scanner.home)
    emit(entries, text: lines(entries.map { "\(size($0.bytes))\t\($0.url.path)" }))

case "developer":
    let report = scanner.scanDeveloper()
    let text = lines(
        ["Projects"] + itemLines(report.projects).map { "  \($0)" }
            + ["Shared"] + itemLines(report.shared).map { "  \($0)" })
    emit(report, text: text)

case "cloud":
    let report = scanner.scanCloud(minimumBytes: minimum ?? 10_000_000)
    let text = lines(
        ["In iCloud Drive, also on this Mac"] + itemLines(report.files).map { "  \($0)" }
            + ["Other cloud folders, measured only"]
            + itemLines(report.otherServices).map { "  \($0)" })
    emit(report, text: text)

case "apps":
    let apps = scanner.installedApps()
    emit(apps, text: lines(apps.map { "\($0.name)\t\($0.version)\t\($0.url.path)" }))

case "background":
    let items = scanner.backgroundItems()
    emit(items, text: lines(items.map { "\($0.label)\t\($0.program)" }))

case "browsers":
    let data = scanner.scanBrowsers()
    emit(data, text: lines(data.map { "\($0.browser) \($0.kind.rawValue.lowercased())\t\(size($0.bytes))" }))

case "safety":
    let findings = scanner.scanSafety()
    emit(findings, text: lines(findings.map { "\($0.title)\t\($0.reason)\t\($0.url.path)" }))

case "virus":
    guard VirusScanner.isInstalled else {
        fail("ClamAV isn't installed. With Homebrew: brew install clamav")
    }
    let target = chosen ?? scanner.home.appendingPathComponent("Downloads")
    let report = VirusReport(folder: target.path, outcome: VirusScanner.scan(target))
    emit(report, text: report.text)
    // Scripts can tell a clean scan from flagged files and from a failed scan.
    exit(report.exitCode)

case "mail":
    let mailbox: MailFolder
    switch options["--box"] ?? "inbox" {
    case "inbox": mailbox = .inbox
    case "junk": mailbox = .junk
    case "drafts": mailbox = .drafts
    default: fail("--box must be inbox, junk or drafts")
    }
    guard let messages = MailBridge.list(mailbox) else {
        fail("Mail didn't answer. macOS may ask whether your terminal app can control Mail; allow it, then try again.")
    }
    let senders = MailSender.group(messages)
    emit(senders, text: lines(senders.map {
        "\($0.address)\t\($0.messages.count) messages\t\(size($0.bytes))"
    }))

case "tabs":
    guard let report = TabBridge.list(TabBridge.browsers.map { $0.id }) else {
        fail("No browser answered. macOS may ask whether your terminal app can control your browsers; allow it, then try again.")
    }
    let text = lines(
        report.tabs.map { "\($0.browser)\t\($0.title)\t\($0.url)" }
            + report.failed.map { "\($0) didn't answer" })
    emit(report, text: text)

case "wifi":
    guard let networks = SavedWiFi.list() else {
        fail("This Mac has no Wi-Fi, or macOS didn't share the saved networks.")
    }
    emit(networks, text: lines(networks))

default:
    fail("Unknown scan \(command). Run unlagged-cli --help to see the list.")
}
