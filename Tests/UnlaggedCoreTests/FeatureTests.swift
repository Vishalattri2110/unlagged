import XCTest
@testable import UnlaggedCore

/// Runs against a throwaway home folder, never the real one.
final class FeatureTests: XCTestCase {
    var home: URL!
    var scanner: DiskScanner!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        scanner = DiskScanner(home: home, applications: [home.appendingPathComponent("Applications")])
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    @discardableResult
    func write(_ path: String, _ data: Data = Data(repeating: 7, count: 20_000)) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    func testDuplicatesMatchOnContentNotJustSize() throws {
        try write("Documents/a.bin")
        try write("Pictures/b.bin")
        try write("Pictures/other.bin", Data(repeating: 9, count: 20_000))
        // Same size and same first 64 KB, different ending.
        try write("Movies/x.bin", Data(repeating: 1, count: 70_000) + Data([1]))
        try write("Movies/y.bin", Data(repeating: 1, count: 70_000) + Data([2]))
        let groups = scanner.scanDuplicates(minimumBytes: 1_000)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].copies.map(\.name)), ["a.bin", "b.bin"])
    }

    func testDuplicatesSkipProjectsAndLibrary() throws {
        try write("Documents/a.bin")
        try write("Work/app/package.json", Data("{}".utf8))
        try write("Work/app/assets/a.bin")
        try write("Library/a.bin")
        try write("Tools/env/pyvenv.cfg", Data("x".utf8))
        try write("Tools/env/lib/a.bin")
        try write("Tools/python/site-packages/a.bin")
        XCTAssertTrue(scanner.scanDuplicates(minimumBytes: 1_000).isEmpty)
    }

    func testDuplicatesNeverRemoveEveryCopy() throws {
        let first = CleanItem(url: try write("Documents/a.bin"), bytes: 1)
        let second = CleanItem(url: try write("Documents/b.bin"), bytes: 1)
        let group = DuplicateGroup(id: "x", copies: [first, second])
        XCTAssertEqual(group.removable(selected: [second.id]), [second])
        XCTAssertTrue(group.removable(selected: [first.id, second.id]).isEmpty)
        try FileManager.default.removeItem(at: first.url)
        XCTAssertTrue(group.removable(selected: [second.id]).isEmpty)
    }

    func testDownloadsSeparatesInstallersFromOldFiles() throws {
        try write("Downloads/setup.dmg")
        try write("Downloads/notes.txt")
        let today = scanner.scanDownloads()
        XCTAssertEqual(today.map(\.id), ["installers"])
        let later = scanner.scanDownloads(now: Date().addingTimeInterval(60 * 86_400))
        XCTAssertEqual(later.map(\.id), ["installers", "old"])
        XCTAssertTrue(later.allSatisfy { !$0.selectedByDefault })
    }

    func testUnfinishedDownloadsWaitADay() throws {
        try write("Downloads/movie.crdownload")
        XCTAssertTrue(scanner.scanDownloads().isEmpty)
        let later = scanner.scanDownloads(now: Date().addingTimeInterval(2 * 86_400))
        XCTAssertEqual(later.map(\.id), ["partial"])
    }

    func testBackupsAndArchivesNeverStartTicked() throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["Device Name": "Test phone"], format: .xml, options: 0)
        try write("Library/Application Support/MobileSync/Backup/0001/Info.plist", info)
        try write("Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive/data")
        let groups = scanner.scanClutter()
        XCTAssertEqual(groups.map(\.id), ["archives", "backups"])
        XCTAssertTrue(groups.allSatisfy { !$0.selectedByDefault })
        XCTAssertEqual(groups[1].items[0].note, "Test phone")
    }

    func testLowSpaceWarnsOnceADay() {
        let full = DiskSpace(total: 100, free: 5)
        let now = Date()
        XCTAssertTrue(LowSpace.shouldWarn(full, last: nil, now: now))
        XCTAssertFalse(LowSpace.shouldWarn(full, last: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(LowSpace.shouldWarn(full, last: now.addingTimeInterval(-90_000), now: now))
        XCTAssertFalse(LowSpace.shouldWarn(DiskSpace(total: 100, free: 50), last: nil, now: now))
    }

    func testLeftoversSkipInstalledDevelopersAndApple() throws {
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.present.editor"], format: .xml, options: 0)
        try write("Applications/Editor.app/Contents/Info.plist", info)
        try write("Library/Caches/com.present.helper/data")
        try write("Library/Caches/com.apple.thing/data")
        try write("Library/Caches/Plain Name/data")
        try write("Library/Caches/org.swift.swiftpm/data")
        try write("Library/Caches/com.gone.app/data")
        // A fixed answer keeps the test independent of what's installed here.
        XCTAssertEqual(scanner.scanLeftovers(isInstalled: { _ in false }).map(\.name), ["com.gone.app"])
    }

    func testLeftoversAskMacOSAboutAppsOutsideApplications() throws {
        try write("Library/Caches/com.outside.editor/data")
        try write("Library/Caches/com.gone.app/data")
        // macOS knows about com.outside.editor even though it isn't in Applications.
        let found = scanner.scanLeftovers(isInstalled: { $0 == "com.outside.editor" })
        XCTAssertEqual(found.map(\.name), ["com.gone.app"])
    }

    func testBackgroundItemsFlagMissingPrograms() throws {
        func agent(_ label: String, _ program: String) throws {
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["Label": label, "ProgramArguments": [program]],
                format: .xml, options: 0)
            try write("Library/LaunchAgents/\(label).plist", data)
        }
        try agent("com.example.ok", "/bin/ls")
        try agent("com.example.gone", "/nowhere/tool")
        let items = scanner.backgroundItems(shared: [])
        XCTAssertEqual(items.map(\.programMissing), [true, false])
        XCTAssertTrue(items.allSatisfy(\.removable))
    }

    func testSpaceMapListsLargestFirst() throws {
        try write("small/a", Data(repeating: 1, count: 5_000))
        try write("large/a", Data(repeating: 1, count: 500_000))
        XCTAssertEqual(scanner.measure(home).map(\.name), ["large", "small"])
    }

    func testNewScopesStayInTheirFolders() {
        let safety = scanner.safety
        func allows(_ path: String, _ scope: SafetyGuard.Scope) -> Bool {
            safety.allows(home.appendingPathComponent(path), scope: scope)
        }
        XCTAssertTrue(allows("Downloads/file.zip", .downloads))
        XCTAssertFalse(allows("Downloads", .downloads))
        XCTAssertFalse(allows("Downloads/folder/file.zip", .downloads))
        XCTAssertFalse(allows("Documents/file.zip", .downloads))
        XCTAssertTrue(allows("Library/LaunchAgents/com.example.a.plist", .backgroundItems))
        XCTAssertFalse(allows("Library/LaunchAgents/com.apple.a.plist", .backgroundItems))
        XCTAssertTrue(allows("Library/Caches/com.gone.app", .leftovers))
        XCTAssertFalse(allows("Library/Preferences/com.gone.app", .leftovers))
        XCTAssertFalse(allows("Library/Application Support/Notes", .leftovers))
    }
}
