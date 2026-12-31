import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes copies of photos without the details that say where and with what
/// they were taken. The original file is never changed.
public enum PhotoPrivacy {
    public struct Cleaned: Identifiable, Sendable {
        public let original: URL
        public let copy: URL
        /// What the copy no longer carries, such as "Location" or "Camera details".
        public let removed: [String]

        public var id: String { copy.path }
    }

    /// Writes a copy beside the photo, or into `folder`. Only what a viewer
    /// needs to show it upright and in the right colours is kept.
    public static func clean(_ url: URL, into folder: URL? = nil) -> Cleaned? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }

        var kept: [CFString: Any] = [:]
        if let orientation = properties[kCGImagePropertyOrientation] {
            kept[kCGImagePropertyOrientation] = orientation
        }

        let target = folder ?? url.deletingLastPathComponent()
        var type = CGImageSourceGetType(source) ?? UTType.jpeg.identifier as CFString
        var copy = copyURL(for: url, in: target)
        var destination = CGImageDestinationCreateWithURL(copy as CFURL, type, 1, nil)
        if destination == nil {
            // WebP and a few other formats can be read but not written back.
            type = UTType.jpeg.identifier as CFString
            copy = copyURL(for: url, in: target, pathExtension: "jpg")
            destination = CGImageDestinationCreateWithURL(copy as CFURL, type, 1, nil)
        }
        guard let destination else { return nil }
        // Adding the source image would keep its metadata. Adding the pixels
        // on their own means only the properties passed here are written.
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, kept as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }

        return Cleaned(original: url, copy: copy, removed: privateDetails(in: properties))
    }

    /// What a photo says about its place and its camera.
    static func privateDetails(in properties: [CFString: Any]) -> [String] {
        var found: [String] = []
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any], !gps.isEmpty {
            found.append("Location")
        }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        if tiff[kCGImagePropertyTIFFMake] != nil || tiff[kCGImagePropertyTIFFModel] != nil
            || exif[kCGImagePropertyExifLensModel] != nil
            || exif[kCGImagePropertyExifBodySerialNumber] != nil {
            found.append("Camera details")
        }
        return found
    }

    /// "Holiday.jpg" becomes "Holiday-private.jpg", then "Holiday-private 2.jpg".
    static func copyURL(for url: URL, in folder: URL, pathExtension: String? = nil) -> URL {
        let base = url.deletingPathExtension().lastPathComponent
        let suffix = pathExtension ?? url.pathExtension
        var attempt = 1
        while true {
            let name = attempt == 1 ? "\(base)-private" : "\(base)-private \(attempt)"
            let candidate = folder.appendingPathComponent(
                suffix.isEmpty ? name : "\(name).\(suffix)")
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            attempt += 1
        }
    }
}
