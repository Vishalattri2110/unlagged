import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes copies of photos without the details that say where and with what
/// they were taken. The original file is never changed.
public enum PhotoPrivacy {
    /// How much detail the new copy keeps. High, so a private copy still looks
    /// like the original.
    public static let quality = 0.95

    public struct Cleaned: Identifiable, Sendable {
        public let original: URL
        public let copy: URL
        /// What the copy no longer carries, such as "Location" or "Camera details".
        public let removed: [String]

        public var id: String { copy.path }
    }

    /// What happened to a set of photos. Nothing is dropped silently: every
    /// photo is either copied, skipped or reported as failed.
    public struct Batch: Sendable {
        public let copies: [Cleaned]
        /// Animated images, left alone because a still copy would keep only
        /// their first frame.
        public let skipped: [URL]
        /// Photos that couldn't be copied, or whose copy still had private details.
        public let failed: [URL]
    }

    enum Outcome {
        case cleaned(Cleaned)
        case animated
        case failed
    }

    /// Writes a copy beside the photo, or into `folder`. Only what a viewer
    /// needs to show it upright and in the right colours is kept.
    public static func clean(_ url: URL, into folder: URL? = nil) -> Cleaned? {
        guard case .cleaned(let copy) = attempt(url, into: folder) else { return nil }
        return copy
    }

    /// Copies each photo and says which ones were skipped or failed, so a
    /// partial result is never reported as a complete one.
    public static func cleanAll(_ urls: [URL], into folder: URL? = nil) -> Batch {
        var copies: [Cleaned] = []
        var skipped: [URL] = []
        var failed: [URL] = []
        for url in urls {
            switch attempt(url, into: folder) {
            case .cleaned(let copy): copies.append(copy)
            case .animated: skipped.append(url)
            case .failed: failed.append(url)
            }
        }
        return Batch(copies: copies, skipped: skipped, failed: failed)
    }

    static func attempt(_ url: URL, into folder: URL?) -> Outcome {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return .failed }

        // Animated images would keep only their first frame. Leave them alone.
        if CGImageSourceGetCount(source) > 1 { return .animated }

        var kept: [CFString: Any] = [:]
        if let orientation = properties[kCGImagePropertyOrientation] {
            kept[kCGImagePropertyOrientation] = orientation
        }

        let target = folder ?? url.deletingLastPathComponent()
        var type = CGImageSourceGetType(source) ?? UTType.jpeg.identifier as CFString
        var copy = copyURL(for: url, in: target)
        var writer = CGImageDestinationCreateWithURL(copy as CFURL, type, 1, nil)
        if writer == nil {
            // WebP and a few other formats can be read but not written back.
            type = UTType.jpeg.identifier as CFString
            copy = copyURL(for: url, in: target, pathExtension: "jpg")
            writer = CGImageDestinationCreateWithURL(copy as CFURL, type, 1, nil)
        }
        guard let writer else { return .failed }
        // Re-encoding compresses the pixels again, so ask for high quality.
        CGImageDestinationSetProperties(writer, [
            kCGImageDestinationLossyCompressionQuality: quality,
        ] as CFDictionary)
        // Adding the source image would keep its metadata. Adding the pixels
        // on their own means only the properties passed here are written.
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return .failed }
        CGImageDestinationAddImage(writer, image, kept as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { return .failed }

        // Read the finished copy back and make sure nothing private survived.
        // The app only says the details are gone once they really are.
        guard let finished = CGImageSourceCreateWithURL(copy as CFURL, nil),
              let copiedProperties = CGImageSourceCopyPropertiesAtIndex(
                  finished, 0, nil) as? [CFString: Any],
              privateDetails(in: copiedProperties).isEmpty
        else {
            try? FileManager.default.removeItem(at: copy)
            return .failed
        }

        return .cleaned(Cleaned(original: url, copy: copy, removed: privateDetails(in: properties)))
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
            || exif[kCGImagePropertyExifLensMake] != nil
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
