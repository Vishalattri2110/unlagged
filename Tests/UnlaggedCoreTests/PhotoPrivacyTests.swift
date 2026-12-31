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

    /// A small photo that says where and with what it was taken.
    func photo(_ name: String) throws -> URL {
        let url = home.appendingPathComponent(name)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.4, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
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
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    func testCopyLeavesOutLocationAndCamera() throws {
        let original = try photo("holiday.jpg")
        let cleaned = try XCTUnwrap(PhotoPrivacy.clean(original))
        XCTAssertEqual(cleaned.copy.lastPathComponent, "holiday-private.jpg")
        XCTAssertEqual(cleaned.removed, ["Location", "Camera details"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))

        let copy = try XCTUnwrap(CGImageSourceCreateWithURL(cleaned.copy as CFURL, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(copy, 0, nil) as? [CFString: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(tiff[kCGImagePropertyTIFFMake])
        XCTAssertNil(tiff[kCGImagePropertyTIFFModel])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 64)
    }

    func testOriginalKeepsItsDetails() throws {
        let original = try photo("holiday.jpg")
        _ = try XCTUnwrap(PhotoPrivacy.clean(original))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(original as CFURL, nil))
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNotNil(properties[kCGImagePropertyGPSDictionary])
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
}
