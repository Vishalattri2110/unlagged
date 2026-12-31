import SQLite3
import XCTest
@testable import UnlaggedCore

final class ToolTests: XCTestCase {
    func tab(_ index: Int, _ url: String, browser: String = "a", window: String = "1") -> BrowserTab {
        BrowserTab(browser: browser, window: window, index: index, title: "", url: url)
    }

    func testFindsDuplicateTabsAndKeepsTheFirst() {
        let tabs = [tab(0, "x"), tab(1, "y"), tab(2, "x"), tab(0, "x", browser: "b"), tab(3, "")]
        XCTAssertEqual(BrowserTab.duplicates(tabs), [tabs[2].id])
    }

    func testClosesFromTheLastTabBack() {
        let order = TabBridge.closingOrder([
            tab(0, "a"), tab(2, "c"), tab(1, "b", window: "0"), tab(1, "b"),
        ])
        XCTAssertEqual(order.map(\.index), [1, 2, 1, 0])
        XCTAssertEqual(order.first?.window, "0")
    }

    func testReadsSavedNetworks() {
        let text = "Preferred networks on en0:\n\tHome Wi-Fi\n\tCafe; guest\n"
        XCTAssertEqual(SavedWiFi.parse(Data(text.utf8)), ["Home Wi-Fi", "Cafe; guest"])
    }

    func testReadsUnsubscribeLinks() {
        let headers = """
        From: Shop <news@shop.com>
        List-Unsubscribe: <mailto:leave@shop.com?subject=stop>,
         <https://shop.com/leave?id=1>
        Subject: Sale
        """
        XCTAssertEqual(MailBridge.unsubscribeLink(in: headers)?.absoluteString,
                       "https://shop.com/leave?id=1")
        XCTAssertEqual(MailBridge.unsubscribeLink(
            in: "List-Unsubscribe: <mailto:leave@shop.com>\n")?.scheme, "mailto")
        XCTAssertNil(MailBridge.unsubscribeLink(in: "List-Unsubscribe: <file:///etc/hosts>\n"))
        XCTAssertNil(MailBridge.unsubscribeLink(in: "Subject: Hello\n"))
    }

    func testCompactsAnIndexAndRefusesOtherFiles() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        XCTAssertEqual(MailIndex.tidy(home: home), .noAccess)
        let folder = home.appendingPathComponent("Library/Mail/V10/MailData")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let index = folder.appendingPathComponent("Envelope Index")

        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(index.path, &database), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(database, """
            CREATE TABLE t (x BLOB);
            WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 500)
            INSERT INTO t SELECT randomblob(2000) FROM n;
            DELETE FROM t WHERE rowid > 5;
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
        guard case .done(let saved) = MailIndex.tidy(home: home) else { return XCTFail() }
        XCTAssertGreaterThan(saved, 500_000)

        try Data(repeating: 7, count: 5_000).write(to: index)
        XCTAssertEqual(MailIndex.tidy(home: home), .failed)
    }

    func testRecentItemsLeaveFavoritesAlone() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let lists = home.appendingPathComponent(RecentItems.folder)
        let perApp = lists.appendingPathComponent(RecentItems.perApp)
        try FileManager.default.createDirectory(at: perApp, withIntermediateDirectories: true)
        let prefix = "com.apple.LSSharedFileList."
        for name in ["RecentDocuments.sfl3", "FavoriteItems.sfl3", "FavoriteVolumes.sfl3"] {
            try Data([1]).write(to: lists.appendingPathComponent(prefix + name))
        }
        try Data([1]).write(to: perApp.appendingPathComponent("com.example.app.sfl3"))
        let found = DiskScanner(home: home, applications: []).scanBrowsers()
        XCTAssertEqual(found.map(\.kind), [.recent])
        XCTAssertEqual(Set(found[0].files.map(\.name)),
                       [prefix + "RecentDocuments.sfl3", "com.example.app.sfl3"])
    }
}
