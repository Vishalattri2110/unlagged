import XCTest
@testable import UnlaggedCore

/// JSON output is what `--json` prints, so results have to survive a round trip.
final class JSONTests: XCTestCase {
    func testCleanItemRoundTrips() throws {
        let item = CleanItem(
            url: URL(fileURLWithPath: "/tmp/unlagged/example.bin"), bytes: 2048, note: "Downloads")
        let data = try XCTUnwrap(JSONOutput.data(item))
        XCTAssertEqual(try JSONDecoder().decode(CleanItem.self, from: data), item)
    }

    func testClutterGroupRoundTrips() throws {
        let group = ClutterGroup(
            id: "caches", title: "App caches", detail: "Temporary files apps recreate.",
            symbol: "shippingbox", selectedByDefault: true,
            items: [CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/cache.bin"), bytes: 1024)])
        let data = try XCTUnwrap(JSONOutput.data(group))
        let decoded = try JSONDecoder().decode(ClutterGroup.self, from: data)
        XCTAssertEqual(decoded.id, group.id)
        XCTAssertEqual(decoded.title, group.title)
        XCTAssertEqual(decoded.items, group.items)
        XCTAssertEqual(decoded.bytes, 1024)
    }

    func testDuplicateGroupRoundTrips() throws {
        let copies = [
            CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/a.bin"), bytes: 500),
            CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/b.bin"), bytes: 500),
        ]
        let group = DuplicateGroup(id: "abc", copies: copies)
        let data = try XCTUnwrap(JSONOutput.data(group))
        let decoded = try JSONDecoder().decode(DuplicateGroup.self, from: data)
        XCTAssertEqual(decoded.copies, copies)
        XCTAssertEqual(decoded.extraBytes, 500)
    }

    func testSpaceEntryRoundTrips() throws {
        let entry = SpaceEntry(url: URL(fileURLWithPath: "/tmp/unlagged/Movies"), bytes: 900, canOpen: true)
        let data = try XCTUnwrap(JSONOutput.data(entry))
        XCTAssertEqual(try JSONDecoder().decode(SpaceEntry.self, from: data).name, "Movies")
    }

    func testDeveloperScanRoundTrips() throws {
        let report = DeveloperScan(
            projects: [CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/app/node_modules"), bytes: 10)],
            shared: [CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/.gradle"), bytes: 20)])
        let data = try XCTUnwrap(JSONOutput.data(report))
        let decoded = try JSONDecoder().decode(DeveloperScan.self, from: data)
        XCTAssertEqual(decoded.projects, report.projects)
        XCTAssertEqual(decoded.shared, report.shared)
    }

    func testCloudReportRoundTrips() throws {
        var report = CloudReport()
        report.files = [CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/iCloud/a.bin"), bytes: 5)]
        let data = try XCTUnwrap(JSONOutput.data(report))
        XCTAssertEqual(try JSONDecoder().decode(CloudReport.self, from: data).files, report.files)
    }

    func testSafetyFindingRoundTrips() throws {
        let finding = SafetyFinding(
            url: URL(fileURLWithPath: "/tmp/unlagged/Odd.app"), title: "Odd",
            reason: "Isn't signed, so its developer can't be confirmed.")
        let data = try XCTUnwrap(JSONOutput.data(finding))
        let decoded = try JSONDecoder().decode(SafetyFinding.self, from: data)
        XCTAssertEqual(decoded.title, finding.title)
        XCTAssertEqual(decoded.reason, finding.reason)
    }

    func testBrowserDataKeepsItsKind() throws {
        let data = BrowserData(
            browser: "Safari", bundleID: "com.apple.Safari", kind: .history,
            files: [CleanItem(url: URL(fileURLWithPath: "/tmp/unlagged/History.db"), bytes: 7)])
        let encoded = try XCTUnwrap(JSONOutput.data(data))
        let decoded = try JSONDecoder().decode(BrowserData.self, from: encoded)
        XCTAssertEqual(decoded.kind, .history)
        XCTAssertEqual(decoded.browser, "Safari")
    }

    func testMailSenderRoundTrips() throws {
        let messages = [
            MailMessage(id: 1, sender: "Shop <news@shop.com>", subject: "Offer",
                        bytes: 1200, date: nil, isRead: false),
        ]
        let sender = MailSender(address: "news@shop.com", name: "Shop", messages: messages)
        let encoded = try XCTUnwrap(JSONOutput.data(sender))
        let decoded = try JSONDecoder().decode(MailSender.self, from: encoded)
        XCTAssertEqual(decoded.address, sender.address)
        XCTAssertEqual(decoded.messages, messages)
        XCTAssertEqual(decoded.unread, 1)
    }

    func testTabReportRoundTrips() throws {
        var report = TabReport()
        report.tabs = [BrowserTab(browser: "Safari", window: "1", index: 0, title: "Home", url: "https://example.com")]
        report.failed = ["com.google.Chrome"]
        let encoded = try XCTUnwrap(JSONOutput.data(report))
        let decoded = try JSONDecoder().decode(TabReport.self, from: encoded)
        XCTAssertEqual(decoded.tabs, report.tabs)
        XCTAssertEqual(decoded.failed, report.failed)
    }

    func testEmptyResultIsStillJSON() throws {
        let data = try XCTUnwrap(JSONOutput.data([CleanItem]()))
        XCTAssertEqual(try JSONDecoder().decode([CleanItem].self, from: data), [])
    }

    func testDatesAreWrittenInISO8601() throws {
        let item = CleanItem(
            url: URL(fileURLWithPath: "/tmp/unlagged/a.bin"), bytes: 1,
            modified: Date(timeIntervalSince1970: 1_700_000_000))
        let text = try XCTUnwrap(JSONOutput.string(item))
        XCTAssertTrue(text.contains("2023-11-14T22:13:20Z"))
    }
}
