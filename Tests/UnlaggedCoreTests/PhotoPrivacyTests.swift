import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import UnlaggedCore

final class PhotoPrivacyTests: XCTestCase {
    var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlagged-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    /// A small picture to write into test files.
    func image(red: CGFloat = 0.4) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        return try XCTUnwrap(context.makeImage())
    }

    /// A small photo that says where and with what it was taken.
    func photo(_ name: String, type: UTType = .jpeg) throws -> URL {
        let url = home.appendingPathComponent(name)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, type.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 11.0,
                kCGImagePropertyGPSLongitude: 78.0,
            ] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "TestCam",
                kCGImagePropertyTIFFModel: "Model 1",
            ] as [CFString: Any],
        ]
        CGImageDestinationAddImage(destination, try image(), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    func copyProperties(_ url: URL) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    func testCopyLeavesOutLocationAndCamera() throws {
        let original = try photo("holiday.jpg")
        let cleaned = try XCTUnwrap(PhotoPrivacy.clean(original))
        XCTAssertEqual(cleaned.copy.lastPathComponent, "holiday-private.jpg")
        XCTAssertEqual(cleaned.removed, ["Location", "Camera details"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))

        let properties = try copyProperties(cleaned.copy)
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(tiff[kCGImagePropertyTIFFMake])
        XCTAssertNil(tiff[kCGImagePropertyTIFFModel])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 64)
    }

    func testHEICCopyLeavesOutLocationAndCamera() throws {
        let original = try photo("holiday.heic", type: .heic)
        let cleaned = try XCTUnwrap(PhotoPrivacy.clean(original))
        XCTAssertEqual(cleaned.copy.lastPathComponent, "holiday-private.heic")
        XCTAssertEqual(cleaned.removed, ["Location", "Camera details"])

        let properties = try copyProperties(cleaned.copy)
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(tiff[kCGImagePropertyTIFFMake])
        XCTAssertNil(tiff[kCGImagePropertyTIFFModel])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 64)
    }

    func testOriginalKeepsItsDetails() throws {
        let original = try photo("holiday.jpg")
        _ = try XCTUnwrap(PhotoPrivacy.clean(original))
        XCTAssertNotNil(try copyProperties(original)[kCGImagePropertyGPSDictionary])
    }

    func testSecondCopyGetsItsOwnName() throws {
        let original = try photo("holiday.jpg")
        _ = PhotoPrivacy.clean(original)
        let second = try XCTUnwrap(PhotoPrivacy.clean(original))
        XCTAssertEqual(second.copy.lastPathComponent, "holiday-private 2.jpg")
    }

    func testCopyCanGoInAnotherFolder() throws {
        let original = try photo("holiday.jpg")
        let folder = home.appendingPathComponent("clean")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cleaned = try XCTUnwrap(PhotoPrivacy.clean(original, into: folder))
        XCTAssertEqual(cleaned.copy.deletingLastPathComponent().path, folder.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cleaned.copy.path))
    }

    func testAFileThatIsNotAPhotoIsLeftAlone() throws {
        let text = home.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: text)
        XCTAssertNil(PhotoPrivacy.clean(text))
    }

    func testBatchReportsFailuresInsteadOfDroppingThem() throws {
        let good = try photo("holiday.jpg")
        let text = home.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: text)
        let batch = PhotoPrivacy.cleanAll([good, text])
        XCTAssertEqual(batch.copies.map(\.original), [good])
        XCTAssertEqual(batch.failed, [text])
        XCTAssertTrue(batch.skipped.isEmpty)
    }

    func testAnimatedImagesAreSkipped() throws {
        let url = home.appendingPathComponent("wiggle.gif")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, 2, nil))
        CGImageDestinationAddImage(destination, try image(red: 0.4), nil)
        CGImageDestinationAddImage(destination, try image(red: 0.8), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        XCTAssertNil(PhotoPrivacy.clean(url))
        let batch = PhotoPrivacy.cleanAll([url])
        XCTAssertEqual(batch.skipped, [url])
        XCTAssertTrue(batch.copies.isEmpty)
        XCTAssertTrue(batch.failed.isEmpty)
    }
}
