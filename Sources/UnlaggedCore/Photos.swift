import CoreGraphics
import Foundation
import ImageIO

/// What one photo looks like, boiled down to numbers that are quick to compare.
struct PhotoPrint: Sendable {
    let item: CleanItem
    let width: Int
    let height: Int
    let taken: Date?
    /// 256 bits: whether each patch is brighter than the one to its right.
    let pattern: [UInt64]
    /// An 8 by 8 miniature, three color values per patch.
    let colors: [UInt8]
    /// A 48 by 48 gray miniature, for spotting small but real differences.
    let detail: [UInt8]
    let sharpness: Double

    var pixels: Int { width * height }

    func looksLike(_ other: PhotoPrint) -> Bool {
        let shape = Double(width) / Double(height)
        let otherShape = Double(other.width) / Double(other.height)
        guard abs(shape - otherShape) / max(shape, otherShape) < 0.03 else { return false }

        // Shots taken moments apart may differ more and still be the same scene.
        var sameMoment = false
        if let taken, let otherTaken = other.taken {
            sameMoment = abs(taken.timeIntervalSince(otherTaken)) <= 120
        }
        let patternGap = zip(pattern, other.pattern).reduce(0) {
            $0 + ($1.0 ^ $1.1).nonzeroBitCount
        }
        guard patternGap <= (sameMoment ? 60 : 24) else { return false }

        let colorGap = zip(colors, other.colors).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        guard Double(colorGap) / Double(max(colors.count, 1)) <= (sameMoment ? 24 : 12)
        else { return false }
        return sameMoment || changedShare(from: other) <= 0.02
    }

    /// Share of patches that differ once overall brightness is evened out. Screenshots
    /// of one app look alike as a whole, so what changed inside them has to count.
    func changedShare(from other: PhotoPrint) -> Double {
        guard !detail.isEmpty, detail.count == other.detail.count else { return 1 }
        let gaps = zip(detail, other.detail).map { Int($0) - Int($1) }
        let typical = gaps.sorted()[gaps.count / 2]
        let changed = gaps.filter { abs($0 - typical) > 12 }.count
        return Double(changed) / Double(gaps.count)
    }

    /// More detail first, then sharper, then larger on disk.
    func isBetter(than other: PhotoPrint) -> Bool {
        if pixels != other.pixels { return pixels > other.pixels }
        if sharpness != other.sharpness { return sharpness > other.sharpness }
        return item.bytes > other.item.bytes
    }
}

extension PhotoPrint {
    init?(url: URL, bytes: Int64, modified: Date?) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWidth = details[kCGImagePropertyPixelWidth] as? Int,
              let rawHeight = details[kCGImagePropertyPixelHeight] as? Int,
              min(rawWidth, rawHeight) >= 200,
              // Long page captures shrink to a sliver, which hides what makes them differ.
              max(rawWidth, rawHeight) <= min(rawWidth, rawHeight) * 3,
              let small = Self.thumbnail(source, longestSide: 512),
              let gray = Self.grayPixels(small, width: 17, height: 16),
              let colors = Self.colorPixels(small, side: 8),
              let detail = Self.grayPixels(small, width: 48, height: 48),
              let full = Self.grayPixels(small, width: small.width, height: small.height)
        else { return nil }

        // The thumbnail has been turned upright, so take the shape from it.
        let turned = (small.width > small.height) != (rawWidth > rawHeight)
        width = turned ? rawHeight : rawWidth
        height = turned ? rawWidth : rawHeight

        var pattern = [UInt64](repeating: 0, count: 4)
        for row in 0..<16 {
            for column in 0..<16 {
                let left = Int(gray[row * 17 + column])
                let right = Int(gray[row * 17 + column + 1])
                let bit = row * 16 + column
                if left > right + 2 { pattern[bit / 64] |= 1 << UInt64(bit % 64) }
            }
        }
        self.pattern = pattern
        self.colors = colors
        self.detail = detail
        sharpness = Self.sharpness(full, width: small.width, height: small.height)

        let exif = details[kCGImagePropertyExifDictionary] as? [CFString: Any]
        taken = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(Self.date)
        item = CleanItem(
            url: url, bytes: bytes, modified: taken ?? modified, note: "\(width) × \(height)")
    }

    static func thumbnail(_ source: CGImageSource, longestSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
            kCGImageSourceShouldCache: false,
        ] as [CFString: Any] as CFDictionary)
    }

    private static func grayPixels(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        draw(image, width: width, height: height, channels: 1,
             space: CGColorSpaceCreateDeviceGray(), info: CGImageAlphaInfo.none.rawValue)
    }

    private static func colorPixels(_ image: CGImage, side: Int) -> [UInt8]? {
        guard let all = draw(
            image, width: side, height: side, channels: 4, space: CGColorSpaceCreateDeviceRGB(),
            info: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        return all.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
    }

    private static func draw(
        _ image: CGImage, width: Int, height: Int, channels: Int, space: CGColorSpace, info: UInt32
    ) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * channels)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * channels, space: space, bitmapInfo: info)
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    /// How strongly neighboring pixels differ. Blurred photos score low.
    private static func sharpness(_ gray: [UInt8], width: Int, height: Int) -> Double {
        guard width > 2, height > 2 else { return 0 }
        var total = 0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let edge = 4 * Int(gray[i]) - Int(gray[i - 1]) - Int(gray[i + 1])
                    - Int(gray[i - width]) - Int(gray[i + width])
                total += edge * edge
            }
        }
        return Double(total) / Double((width - 2) * (height - 2))
    }

    /// Cameras write "2026:01:31 18:05:09".
    static func date(_ text: String) -> Date? {
        let numbers = text.split(whereSeparator: { ": ".contains($0) }).compactMap { Int($0) }
        guard numbers.count == 6 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(
            year: numbers[0], month: numbers[1], day: numbers[2],
            hour: numbers[3], minute: numbers[4], second: numbers[5]))
    }
}

/// Lets several threads hand in results safely.
private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var prints: [PhotoPrint] = []

    func add(_ print: PhotoPrint) {
        lock.lock()
        defer { lock.unlock() }
        prints.append(print)
    }

    var all: [PhotoPrint] {
        lock.lock()
        defer { lock.unlock() }
        return prints
    }
}

extension DiskScanner {
    /// Camera raw files are left out: a raw and JPEG pair is meant to match.
    static let photoTypes: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "png", "tif", "tiff", "webp",
    ]

    /// Groups photos that look alike. The suggested one to keep comes first.
    public func scanSimilarPhotos(
        minimumBytes: Int64 = 50_000, within chosen: URL? = nil
    ) -> [DuplicateGroup] {
        let files = photoFiles(minimumBytes: minimumBytes, within: chosen)
        let collector = Collector()
        DispatchQueue.concurrentPerform(iterations: files.count) { index in
            autoreleasepool {
                let file = files[index]
                if let print = PhotoPrint(url: file.url, bytes: file.bytes, modified: file.modified) {
                    collector.add(print)
                }
            }
        }
        return Self.groupSimilar(collector.all)
    }

    /// Each photo is compared with the first in a group, so a slow drift
    /// through a long shoot can't chain unrelated pictures together.
    static func groupSimilar(_ prints: [PhotoPrint]) -> [DuplicateGroup] {
        let ordered = prints.sorted {
            let left = $0.item.modified ?? .distantPast
            let right = $1.item.modified ?? .distantPast
            return left == right ? $0.item.id < $1.item.id : left < right
        }
        var groups: [[PhotoPrint]] = []
        for photo in ordered {
            // Recent groups first: the best match is usually close in time.
            if let match = groups.lastIndex(where: { $0[0].looksLike(photo) }) {
                groups[match].append(photo)
            } else {
                groups.append([photo])
            }
        }
        return groups
            .filter { $0.count > 1 }
            .map { group in
                let copies = group.sorted { $0.isBetter(than: $1) }.map(\.item)
                return DuplicateGroup(id: group[0].item.id, copies: copies)
            }
            .sorted { $0.extraBytes > $1.extraBytes }
    }

    private func photoFiles(minimumBytes: Int64, within chosen: URL?) -> [CleanItem] {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .totalFileAllocatedSizeKey,
            .contentModificationDateKey,
        ]
        let guardrail = safety
        var files: [CleanItem] = []
        for folder in searchRoots(chosen) {
            let name = folder.lastPathComponent
            if name.hasPrefix(".") || name == "Library" || name == "Applications" { continue }
            if Self.isProject(folder) { continue }
            guard let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }
            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: keys) else { continue }
                if values.isDirectory == true {
                    if SafetyGuard.isPhotoLibrary(url.lastPathComponent) || Self.isProject(url) {
                        walker.skipDescendants()
                    }
                    continue
                }
                guard values.isRegularFile == true,
                      Self.photoTypes.contains(url.pathExtension.lowercased()),
                      // Zero space used means the photo is only in the cloud.
                      let used = values.totalFileAllocatedSize, used > 0,
                      Int64(used) >= minimumBytes,
                      guardrail.allows(url, scope: .largeFiles)
                else { continue }
                files.append(CleanItem(
                    url: url, bytes: Int64(used), modified: values.contentModificationDate))
            }
        }
        return files
    }
}

public enum PhotoPreview {
    public static func load(_ url: URL, longestSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return PhotoPrint.thumbnail(source, longestSide: longestSide)
    }
}
