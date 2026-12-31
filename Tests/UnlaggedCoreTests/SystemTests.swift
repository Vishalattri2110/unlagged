import XCTest
@testable import UnlaggedCore

final class SystemTests: XCTestCase {
    func testComparesVersionsByNumber() {
        XCTAssertTrue(UpdateChecker.isNewer("2.10", than: "2.9"))
        XCTAssertTrue(UpdateChecker.isNewer("3.0", than: "3.0-beta2"))
        XCTAssertFalse(UpdateChecker.isNewer("3.0-beta2", than: "3.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.2", than: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.2.0", than: "1.2"))
        XCTAssertFalse(UpdateChecker.isNewer("", than: "14.0"))
    }

    func testReadsDeveloperFeeds() {
        let feed = """
        <rss xmlns:sparkle="x"><channel>
        <item><enclosure url="a" sparkle:version="100" sparkle:shortVersionString="1.0"/></item>
        <item><sparkle:version>120</sparkle:version>
          <sparkle:shortVersionString>1.2</sparkle:shortVersionString></item>
        <item><sparkle:version>130</sparkle:version><sparkle:channel>beta</sparkle:channel></item>
        <item><sparkle:version>140</sparkle:version>
          <sparkle:minimumSystemVersion>999.0</sparkle:minimumSystemVersion></item>
        </channel></rss>
        """
        let newest = FeedReader.newest(in: Data(feed.utf8))
        XCTAssertEqual(newest?.build, "120")
        XCTAssertEqual(newest?.name, "1.2")
        XCTAssertNil(FeedReader.newest(in: Data("<html>Not a feed</html>".utf8)))
    }

    func testReadsAppStoreAnswers() {
        let json = #"{"results":[{"version":"4.1","trackViewUrl":"https://apps.apple.com/app/id1"}]}"#
        XCTAssertEqual(UpdateChecker.storeEntry(from: Data(json.utf8))?.version, "4.1")
        XCTAssertNotNil(UpdateChecker.storeEntry(from: Data(json.utf8))?.page)
        let odd = #"{"results":[{"version":"4.1","trackViewUrl":"https://example.com/app"}]}"#
        XCTAssertNil(UpdateChecker.storeEntry(from: Data(odd.utf8))?.page)
        XCTAssertNil(UpdateChecker.storeEntry(from: Data(#"{"results":[]}"#.utf8)))
    }

    /// Checks the commands without running any of them.
    func testMaintenanceCommandsArePlainAndPresent() {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/-"))
        for task in MaintenanceTask.all {
            for command in task.commands {
                XCTAssertTrue(FileManager.default.isExecutableFile(atPath: command[0]), command[0])
                for word in command {
                    XCTAssertNil(word.rangeOfCharacter(from: allowed.inverted), word)
                }
            }
        }
    }
}
