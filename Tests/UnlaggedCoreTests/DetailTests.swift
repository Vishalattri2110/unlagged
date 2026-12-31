import XCTest
@testable import UnlaggedCore

final class DetailTests: XCTestCase {
    func testAddsHelpersToTheirApp() {
        let list = SystemMonitor.parse("""
          1  10.0  1000 /Applications/Web View.app/Contents/MacOS/Web View
          2  20.0  3000 /Applications/Web View.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper
          3   5.0   500 /Applications/Notes.app/Contents/MacOS/Notes
          4  50.0  9000 /usr/libexec/something
        """)
        let apps = AppUsage.group(list)
        XCTAssertEqual(apps.map(\.name), ["Web View", "Notes"])
        XCTAssertEqual(apps[0].processor, 30)
        XCTAssertEqual(apps[0].memory, 4_000 * 1024)
    }

    func testReadsThisMac() {
        XCTAssertFalse(MacInfo.chip.isEmpty)
        XCTAssertLessThan(MacInfo.started ?? .distantFuture, Date())
        XCTAssertGreaterThanOrEqual(MacInfo.swapUsed, 0)
        let monitor = SystemMonitor()
        _ = monitor.read()
        Thread.sleep(forTimeInterval: 0.3)
        let reading = monitor.read()
        XCTAssertLessThanOrEqual(reading.system, reading.processor)
        XCTAssertEqual(
            reading.memoryApps + reading.memoryWired + reading.memoryCompressed, reading.memoryUsed)
    }

    func testRatesWiFiSecurity() {
        XCTAssertEqual(WiFiSafety.rate(0), .open)
        XCTAssertEqual(WiFiSafety.rate(3), .outdated)
        XCTAssertEqual(WiFiSafety.rate(11), .good)
        XCTAssertEqual(WiFiSafety.rate(Int.max), .unknown)
    }

    func testDiskSharesAddUpToUsedSpace() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent("Movies")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 50_000).write(to: folder.appendingPathComponent("a"))
        let shares = DiskScanner(home: home, applications: []).diskShares(used: 1_000_000)
        XCTAssertEqual(shares.map(\.name), ["Movies", "macOS and everything else"])
        XCTAssertEqual(shares.reduce(Int64(0)) { $0 + $1.bytes }, 1_000_000)
    }
}
