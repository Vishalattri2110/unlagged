import XCTest
@testable import UnlaggedCore

final class MailTests: XCTestCase {
    let json = """
    [{"id":1,"sender":"Shop <News@shop.com>","subject":"Sale","bytes":100,"date":10,"read":false},
     {"id":2,"sender":"\\"Shop team\\" <news@shop.com>","subject":"More","bytes":50,"date":20,"read":true},
     {"id":3,"sender":"friend@example.com","subject":"Hello","bytes":10,"date":null,"read":true}]
    """

    func testGroupsMessagesBySender() throws {
        let messages = try XCTUnwrap(MailBridge.parse(Data(json.utf8)))
        let senders = MailSender.group(messages)
        XCTAssertEqual(senders.map(\.address), ["news@shop.com", "friend@example.com"])
        XCTAssertEqual(senders[0].messages.map(\.id), [2, 1])
        XCTAssertEqual(senders[0].bytes, 150)
        XCTAssertEqual(senders[0].unread, 1)
        XCTAssertTrue(senders[0].looksLikeBulk)
        XCTAssertFalse(senders[1].looksLikeBulk)
        XCTAssertNil(MailBridge.parse(Data("not json".utf8)))
    }

    func testReadsSenderNames() {
        XCTAssertEqual(MailSender.split("<a@b.com>").name, "a@b.com")
        XCTAssertEqual(MailSender.split("").name, "No sender")
    }

    func testAlertsOnlyForRealProblems() {
        func device(_ battery: String?) -> ConnectedDevice {
            ConnectedDevice(id: "1", name: "Mouse", kind: "Mouse", battery: battery)
        }
        let quiet = HelperAlert.find(
            pressure: .high, trash: 1_000, devices: [device("80%"), device(nil)],
            disks: [ExternalDisk(name: "Backup", total: 100, free: 50)])
        XCTAssertTrue(quiet.isEmpty)
        let busy = HelperAlert.find(
            pressure: .critical, trash: 9_000_000_000, devices: [device("10%")],
            disks: [ExternalDisk(name: "Backup", total: 100, free: 1)])
        XCTAssertEqual(busy.map(\.id), ["memory", "trash", "device 1", "disk Backup"])
    }

    func testAIModelsAreListedButToolSettingsAreNot() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        for path in [".ollama/models/blob", ".ollama/id_ed25519"] {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 5_000).write(to: url)
        }
        let scanner = DiskScanner(home: home, applications: [])
        let group = try XCTUnwrap(scanner.scanClutter().first { $0.id == "models" })
        XCTAssertEqual(group.items.map(\.name), ["models"])
        XCTAssertFalse(group.selectedByDefault)
        XCTAssertFalse(scanner.safety.allows(
            home.appendingPathComponent(".ollama/id_ed25519"), scope: .clutter))
    }
}
