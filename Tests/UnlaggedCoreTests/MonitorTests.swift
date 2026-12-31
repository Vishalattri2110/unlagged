import XCTest
@testable import UnlaggedCore

final class MonitorTests: XCTestCase {
    func testReadingsAreSensible() {
        let monitor = SystemMonitor()
        _ = monitor.read()
        Thread.sleep(forTimeInterval: 0.3)
        let reading = monitor.read()
        XCTAssertTrue((0...1).contains(reading.processor))
        XCTAssertGreaterThan(reading.memoryUsed, 0)
        XCTAssertLessThanOrEqual(reading.memoryUsed, reading.memoryTotal)
        if let battery = reading.battery { XCTAssertTrue((0...100).contains(battery)) }
        XCTAssertFalse(SystemMonitor.busiest().isEmpty)
    }

    func testNetworkRateSurvivesCounterReset() {
        typealias Count = SystemMonitor.NetworkCount
        let rate = SystemMonitor.rate(
            from: ["en0": Count(down: UInt32.max - 99, up: 0)],
            to: ["en0": Count(down: 100, up: 50), "en1": Count(down: 9, up: 9)], seconds: 2)
        XCTAssertEqual(rate.down, 100)
        XCTAssertEqual(rate.up, 25)
    }

    func testReadsProcessList() {
        let list = SystemMonitor.parse("  12  3.5  2048 Some App\n 9 1,5 1 b\nbad line\n")
        XCTAssertEqual(list.map(\.name), ["Some App", "b"])
        XCTAssertEqual(list[0].memory, 2_097_152)
        XCTAssertEqual(list[1].processor, 1.5)
    }

    func testIgnoringAFolderCoversItsContents() {
        let ignored: Set<String> = ["/Users/a/Keep"]
        XCTAssertTrue(IgnoreList.covers("/Users/a/Keep", ignored))
        XCTAssertTrue(IgnoreList.covers("/Users/a/Keep/deep/file", ignored))
        XCTAssertFalse(IgnoreList.covers("/Users/a/Keeper", ignored))
        XCTAssertFalse(IgnoreList.covers("/Users/a", ignored))
    }

    func testCloudCleanupRefusesOrdinaryFiles() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        let folder = home.appendingPathComponent(DiskScanner.iCloudDrive)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = folder.appendingPathComponent("only-copy.mov")
        try Data(repeating: 1, count: 50_000).write(to: file)

        let scanner = DiskScanner(home: home, applications: [])
        XCTAssertTrue(scanner.scanCloud(minimumBytes: 1).files.isEmpty)
        let report = scanner.removeLocalCopies([CleanItem(url: file, bytes: 1)])
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}
