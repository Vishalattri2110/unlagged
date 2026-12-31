import CoreGraphics
import ImageIO
import XCTest
@testable import UnlaggedCore

final class PhotoTests: XCTestCase {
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

    /// Draws a made-up scene of colored blocks. The same seed gives the same scene.
    func photo(
        _ path: String, seed: UInt64, width: Int = 800, height: Int = 600,
        shift: Double = 0, blocks: Int = 40, taken: String? = nil, chart: UInt64? = nil
    ) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var state = seed
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        func fill(_ rect: CGRect) {
            context.setFillColor(CGColor(red: random(), green: random(), blue: random(), alpha: 1))
            context.fill(rect)
        }
        let w = Double(width), h = Double(height)
        fill(CGRect(x: 0, y: 0, width: w, height: h))
        for _ in 0..<blocks {
            fill(CGRect(
                x: (random() + shift) * w - w * 0.1, y: random() * h - h * 0.1,
                width: (0.1 + random() * 0.3) * w, height: (0.1 + random() * 0.3) * h))
        }
        if let chart {
            // A white panel with a line chart, like a screenshot of one app.
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: w * 0.15, y: h * 0.2, width: w * 0.7, height: h * 0.6))
            state = chart
            context.setStrokeColor(CGColor(red: 0.7, green: 0.1, blue: 0.1, alpha: 1))
            context.setLineWidth(w / 200)
            context.move(to: CGPoint(x: w * 0.15, y: h * (0.25 + random() * 0.5)))
            for step in 1...30 {
                context.addLine(to: CGPoint(
                    x: w * (0.15 + 0.7 * Double(step) / 30), y: h * (0.25 + random() * 0.5)))
            }
            context.strokePath()
        }
        let image = try XCTUnwrap(context.makeImage())
        let output = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        var details: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        if let taken {
            details[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: taken]
        }
        CGImageDestinationAddImage(output, image, details as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(output))
    }

    func groups() -> [[String]] {
        scanner.scanSimilarPhotos(minimumBytes: 1).map { $0.copies.map(\.name) }
    }

    func testGroupsResizedCopiesAndSuggestsTheLargest() throws {
        try photo("Pictures/small.jpg", seed: 1, width: 400, height: 300)
        try photo("Pictures/large.jpg", seed: 1)
        try photo("Pictures/different.jpg", seed: 2)
        XCTAssertEqual(groups(), [["large.jpg", "small.jpg"]])
    }

    func testDifferentScenesStayApart() throws {
        for seed in 1...12 { try photo("Pictures/\(seed).jpg", seed: UInt64(seed)) }
        XCTAssertEqual(groups(), [])
    }

    func testPlainPicturesNeedMatchingColors() throws {
        try photo("Pictures/a.jpg", seed: 3, blocks: 0)
        try photo("Pictures/b.jpg", seed: 900, blocks: 0)
        XCTAssertEqual(groups(), [])
    }

    func testShotsMomentsApartMayDifferMore() throws {
        try photo("Pictures/a.jpg", seed: 5, taken: "2026:01:31 18:05:09")
        try photo("Pictures/b.jpg", seed: 5, shift: 0.015, taken: "2026:01:31 18:05:12")
        XCTAssertEqual(groups().count, 1)
    }

    func testScreenshotsWithDifferentContentStayApart() throws {
        try photo("Pictures/a.jpg", seed: 4, chart: 10)
        try photo("Pictures/b.jpg", seed: 4, chart: 77)
        try photo("Pictures/a-small.jpg", seed: 4, width: 600, height: 450, chart: 10)
        XCTAssertEqual(groups(), [["a.jpg", "a-small.jpg"]])
    }

    func testLongPageCapturesAreSkipped() throws {
        try photo("Pictures/a.jpg", seed: 1, width: 300, height: 1500)
        try photo("Pictures/b.jpg", seed: 1, width: 300, height: 1500)
        XCTAssertEqual(groups(), [])
    }

    func testPhotoLibrariesAndProjectsAreLeftAlone() throws {
        try photo("Pictures/a.jpg", seed: 1)
        try photo("Pictures/Photos Library.photoslibrary/originals/a.jpg", seed: 1)
        try photo("Work/site/images/a.jpg", seed: 1)
        try Data("{}".utf8).write(to: home.appendingPathComponent("Work/site/package.json"))
        XCTAssertEqual(groups(), [])
        XCTAssertFalse(scanner.safety.allows(
            home.appendingPathComponent("Pictures/Photos Library.photoslibrary/originals/a.jpg"),
            scope: .largeFiles))
    }

    func testReadsCameraDates() {
        XCTAssertNotNil(PhotoPrint.date("2026:01:31 18:05:09"))
        XCTAssertNil(PhotoPrint.date("not a date"))
    }
}
