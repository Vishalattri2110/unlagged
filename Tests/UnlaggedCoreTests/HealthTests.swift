import XCTest
@testable import UnlaggedCore

final class HealthTests: XCTestCase {
    func judge(
        free: Int64 = 50, pressure: MemoryPressure = .normal,
        heat: ProcessInfo.ThermalState = .nominal, battery: BatteryHealth? = nil
    ) -> HealthReport {
        HealthReport.judge(
            disk: DiskSpace(total: 100, free: free), pressure: pressure, heat: heat, battery: battery)
    }

    func testHealthTakesTheWorstProblemAndExplainsEach() {
        XCTAssertEqual(judge().level, .good)
        XCTAssertTrue(judge().reasons.isEmpty)
        XCTAssertEqual(judge(free: 8).level, .attention)
        let bad = judge(free: 2, pressure: .high)
        XCTAssertEqual(bad.level, .urgent)
        XCTAssertEqual(bad.reasons.count, 2)
        XCTAssertEqual(judge(heat: .critical).level, .urgent)
        let worn = BatteryHealth(condition: "Service Recommended", cycles: 1200, capacity: "70%")
        XCTAssertEqual(judge(battery: worn).level, .attention)
    }

    func testReadsBatteryDetails() {
        let json = """
        {"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{
          "sppower_battery_cycle_count":120,"sppower_battery_health":"Good",
          "sppower_battery_health_maximum_capacity":"92%"}}]}
        """
        XCTAssertEqual(BatteryHealth.parse(Data(json.utf8)),
                       BatteryHealth(condition: "Good", cycles: 120, capacity: "92%"))
        XCTAssertNil(BatteryHealth.parse(Data("{}".utf8)))
    }

    func testReadsConnectedDevices() {
        let json = """
        {"SPBluetoothDataType":[{"device_connected":[{"Desk mouse":{"device_address":"A1",
          "device_minorType":"Mouse","device_batteryLevelMain":"80%"}}],
          "device_not_connected":[{"Old phone":{"device_address":"B2"}}]}]}
        """
        XCTAssertEqual(ConnectedDevice.parse(Data(json.utf8)),
                       [ConnectedDevice(id: "A1", name: "Desk mouse", kind: "Mouse", battery: "80%")])
    }

    func testReadsSpeedTest() {
        let json = #"{"dl_throughput":25000000,"ul_throughput":5000000}"#
        XCTAssertEqual(SpeedResult.parse(Data(json.utf8)), SpeedResult(down: 25, up: 5))
        XCTAssertNil(SpeedResult.parse(Data("offline".utf8)))
    }

    func testActivityAddsUpByKindAndReadsOlderHistory() throws {
        let old = Data(#"[{"date":0,"items":1,"bytes":5}]"#.utf8)
        let records = try JSONDecoder().decode([CleanRecord].self, from: old) + [
            CleanRecord(date: Date(), items: 1, bytes: 20, kind: "Apps"),
            CleanRecord(date: Date(), items: 2, bytes: 10, kind: "Apps"),
        ]
        let totals = CleanRecord.totals(records)
        XCTAssertEqual(totals.map(\.kind), ["Apps", "Other"])
        XCTAssertEqual(totals.map(\.bytes), [30, 5])
    }

    func testScanStaysInTheChosenFolder() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        for folder in ["Movies", "Music"] {
            let place = home.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 20_000).write(to: place.appendingPathComponent("\(folder).bin"))
        }
        let scanner = DiskScanner(home: home, applications: [])
        XCTAssertEqual(scanner.scanLargeFiles(minimumBytes: 1_000).count, 2)
        let movies = home.appendingPathComponent("Movies")
        XCTAssertEqual(
            scanner.scanLargeFiles(minimumBytes: 1_000, within: movies).map(\.name), ["Movies.bin"])
        XCTAssertTrue(scanner.scanDuplicates(minimumBytes: 1_000, within: movies).isEmpty)
        XCTAssertTrue(scanner.isInsideHome(movies))
        XCTAssertFalse(scanner.isInsideHome(URL(fileURLWithPath: "/Applications")))
    }
}
