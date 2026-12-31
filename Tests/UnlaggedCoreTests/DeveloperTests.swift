import XCTest
@testable import UnlaggedCore

final class DeveloperTests: XCTestCase {
    var home: URL!
    var scanner: DiskScanner!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        scanner = DiskScanner(home: home, applications: [])
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    func write(_ path: String) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 5_000).write(to: url)
    }

    /// Paths found, relative to the throwaway home folder.
    func found() -> Set<String> {
        let root = SafetyGuard.canonical(home) + "/"
        return Set(scanner.scanDeveloper().projects.map {
            String(SafetyGuard.canonical($0.url).dropFirst(root.count))
        })
    }

    func testFindsBuildFoldersBesideTheirProjectFile() throws {
        try write("Work/web/package.json")
        try write("Work/web/node_modules/a/package.json")
        try write("Work/web/node_modules/a/node_modules/b/file")
        try write("Work/app/pubspec.yaml")
        try write("Work/app/build/out")
        try write("Work/app/.dart_tool/state")
        try write("Work/app/ios/Podfile")
        try write("Work/app/ios/Pods/lib")
        XCTAssertEqual(found(), [
            "Work/web/node_modules", "Work/app/build", "Work/app/.dart_tool", "Work/app/ios/Pods",
        ])
    }

    func testIgnoresLookalikesAndTheFlutterSDK() throws {
        try write("Documents/build/thesis.txt")
        try write("Documents/target/photo.jpg")
        try write("flutter/bin/flutter")
        try write("flutter/packages/tool/pubspec.yaml")
        try write("flutter/packages/tool/build/out")
        XCTAssertEqual(found(), [])
    }

    func testKeepsFoldersCommittedToGit() throws {
        guard let git = Tool.git else { throw XCTSkip("git isn't installed") }
        try write("Work/app/Podfile")
        try write("Work/app/Pods/lib")
        let project = home.appendingPathComponent("Work/app").path
        XCTAssertNotNil(Tool.run(git, ["init", project]))
        XCTAssertEqual(found(), ["Work/app/Pods"])
        XCTAssertNotNil(Tool.run(git, ["-C", project, "add", "-f", "Pods"]))
        XCTAssertEqual(found(), [])
    }

    func testGuardRequiresTheProjectFile() throws {
        try write("Work/web/package.json")
        func allows(_ path: String) -> Bool {
            scanner.safety.allows(home.appendingPathComponent(path), scope: .developer)
        }
        XCTAssertTrue(allows("Work/web/node_modules"))
        XCTAssertFalse(allows("Work/web"))
        XCTAssertFalse(allows("Work/web/src"))
        XCTAssertFalse(allows("Work/other/node_modules"))
        XCTAssertFalse(allows("Library/web/node_modules"))
        XCTAssertTrue(allows(".gradle/caches"))
        XCTAssertFalse(allows(".gradle"))
    }

    func testReadsSimulatorList() {
        let json = """
        {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-17-2": [
          {"udid": "A", "name": "Phone", "state": "Booted", "isAvailable": true,
           "dataPathSize": 10, "lastBootedAt": "2026-01-02T03:04:05Z"},
          {"udid": "B", "name": "Old", "state": "Shutdown", "isAvailable": false}
        ]}}
        """
        let list = SimulatorStore.parse(Data(json.utf8))
        XCTAssertEqual(list.map(\.id), ["B", "A"])
        XCTAssertEqual(list[1].system, "iOS 17.2")
        XCTAssertTrue(list[1].isRunning)
        XCTAssertNotNil(list[1].lastUsed)
    }

    func testNeverDeletesRunningSimulatorsOrBadIdentifiers() {
        let running = Simulator(
            id: UUID().uuidString, name: "", system: "", bytes: 0, lastUsed: nil,
            isRunning: true, isAvailable: true)
        let bad = Simulator(
            id: "all", name: "", system: "", bytes: 0, lastUsed: nil,
            isRunning: false, isAvailable: true)
        XCTAssertTrue(SimulatorStore.delete([running, bad]).isEmpty)
    }
}
