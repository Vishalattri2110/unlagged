import XCTest
@testable import UnlaggedCore

final class SafetyGuardTests: XCTestCase {
    let home = URL(fileURLWithPath: "/Users/tester")
    var safety: SafetyGuard {
        SafetyGuard(home: home, applications: [URL(fileURLWithPath: "/Applications")])
    }

    func at(_ path: String) -> URL { home.appendingPathComponent(path) }

    func testClutterAllowsContentsButNotTheFolderItself() {
        XCTAssertTrue(safety.allows(at("Library/Caches/com.example.app"), scope: .clutter))
        XCTAssertFalse(safety.allows(at("Library/Caches"), scope: .clutter))
        XCTAssertFalse(safety.allows(at("Library/Caches/com.apple.Safari"), scope: .clutter))
        XCTAssertFalse(safety.allows(at("Documents/essay.docx"), scope: .clutter))
        XCTAssertFalse(safety.allows(at("Library/Caches/../Keychains/login"), scope: .clutter))
    }

    func testToolSettingsAreProtected() {
        XCTAssertTrue(safety.allows(at(".gradle/caches"), scope: .clutter))
        XCTAssertFalse(safety.allows(at(".gradle/gradle.properties"), scope: .clutter))
        XCTAssertFalse(safety.allows(at(".ssh/id_ed25519"), scope: .clutter))
    }

    func testLargeFilesStayOutOfLibraryAndHiddenFolders() {
        XCTAssertTrue(safety.allows(at("Movies/clip.mov"), scope: .largeFiles))
        XCTAssertFalse(safety.allows(at("Movies"), scope: .largeFiles))
        XCTAssertFalse(safety.allows(at("Library/Mail/data"), scope: .largeFiles))
        XCTAssertFalse(safety.allows(at("Projects/x/.git/pack"), scope: .largeFiles))
        XCTAssertFalse(safety.allows(URL(fileURLWithPath: "/System/file"), scope: .largeFiles))
    }

    func testUninstallNeedsExactNames() {
        let scope = SafetyGuard.Scope.uninstall(bundleID: "com.example.app", appName: "Example")
        XCTAssertTrue(safety.allows(URL(fileURLWithPath: "/Applications/Example.app"), scope: scope))
        XCTAssertTrue(safety.allows(at("Library/Preferences/com.example.app.plist"), scope: scope))
        XCTAssertTrue(safety.allows(at("Library/Application Support/Example"), scope: scope))
        XCTAssertFalse(safety.allows(at("Library/Caches/com.example.app2"), scope: scope))
        XCTAssertFalse(safety.allows(at("Library/Preferences"), scope: scope))
        XCTAssertFalse(safety.allows(URL(fileURLWithPath: "/System/Applications/Mail.app"), scope: scope))
    }

    func testAppleAppsCannotBeUninstalled() {
        let scope = SafetyGuard.Scope.uninstall(bundleID: "com.apple.Safari", appName: "Safari")
        XCTAssertFalse(safety.allows(URL(fileURLWithPath: "/Applications/Safari.app"), scope: scope))
    }
}
