import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the picture of a page small enough to keep. Anyone can have made it.
enum PreviewPictures {
    /// The most room a picture may take in memory, in bytes, as ``fits(width:height:depth:isMoving:)`` counts it: a
    /// small file can be a huge picture. That is an estimate, as what ImageIO really takes depends on the kind.
    /// Measured at this limit on macOS 27.3, it was 140 MB for a lossless WebP, 120 MB for an AVIF, 75 MB for other
    /// WebP, moving or not, and 60 MB or less for the rest.
    private static let mostBytes = 64_000_000.0
    private static let avif = "public.avif"
    /// The most sizes of an icon that are looked at.
    private static let mostSizes = 32
    private static let quality = 0.8

    /// Those that pages use, and that are pixels and nothing else. ImageIO also reads PDF, raw photos, and TIFF, which
    /// packs huge pictures into small files. HEIC isn't among them, as its file can claim to be smaller than the
    /// picture in it, and ImageIO finds out only while it reads that.
    private static let types: Set<String> = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, UTType.webP.identifier,
        UTType.ico.identifier, avif,
    ]

    /// `data` as a JPEG of at most `width` pixels, or as a PNG when it has transparency, and with nothing of what else
    /// was in the file. Nil when it is no picture or too large. A very tall one gets narrower than `width`.
    static func small(_ data: Data, width: Int = 900) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?, types.contains(type), type != avif || isOnlyAV1(data),
            let (index, size) = largest(in: source, isIcon: type == UTType.ico.identifier)
        else { return nil }
        let scale = min(1, Double(width) / size.width, Double(2 * width) / size.height)
        let side = max(1, (max(size.width, size.height) * scale).rounded())
        let thumbnail: [CFString: Any] = [
            // Never the small one that some files have with them, which can show something else.
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, thumbnail as CFDictionary).flatMap(encoded)
    }

    /// Whether all pictures in the AVIF `data` are AV1. It is the same container as HEIC, and ImageIO goes by the name
    /// at its start alone, so one that says AVIF can have a picture of HEIC, or of another kind, in it.
    private static func isOnlyAV1(_ data: Data) -> Bool {
        // A film has its pictures in this, and a page's picture has none.
        guard data.range(of: Data("moov".utf8)) == nil else { return false }
        // Each thing in the container has an entry with this name, which says what it is.
        let entry = Data("infe".utf8)
        // not a text: names in the file
        let known = ["av01", "grid", "Exif", "mime"].map { Data($0.utf8) }
        var hasPicture = false
        var rest = data[...]
        while let found = rest.range(of: entry) {
            rest = rest[found.upperBound...]
            // After it come the version, three flags, the number of the thing in two or four bytes, and two more.
            guard let version = rest.first, version == 2 || version == 3 else { return false }
            let kind = rest.dropFirst(version == 2 ? 8 : 10).prefix(4)
            guard known.contains(kind) else { return false }
            hasPicture = true
        }
        return hasPicture
    }

    /// Whether a picture of that many pixels, with `depth` bits for each color, is small enough to be read. All of the
    /// types above say how deep they are (checked on macOS 27.3), so one that doesn't isn't to be trusted.
    /// One that `isMoving` has several pictures, and ImageIO can have more than one of them in memory for the first.
    static func fits(width: Double, height: Double, depth: Double?, isMoving: Bool) -> Bool {
        guard let depth, (1...16).contains(depth) else { return false }
        return width * height * 4 * max(1, depth / 8) * (isMoving ? 4 : 1) <= mostBytes
    }

    /// The picture to take, and its size as it is shown. An icon has several sizes; of any other file it is the one
    /// that counts as the first. Nil when that one is too large.
    private static func largest(in source: CGImageSource, isIcon: Bool) -> (index: Int, size: CGSize)? {
        let count = CGImageSourceGetCount(source)
        let indices = isIcon ? Array(0..<min(mostSizes, count)) : [CGImageSourceGetPrimaryImageIndex(source)]
        let isMoving = !isIcon && count > 1
        return indices.compactMap { index in size(at: index, in: source, isMoving: isMoving).map { (index, $0) } }
            .max { $0.1.width < $1.1.width }
    }

    private static func size(at index: Int, in source: CGImageSource, isMoving: Bool) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double, width >= 1,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, height >= 1,
            fits(
                width: width, height: height, depth: properties[kCGImagePropertyDepth] as? Double, isMoving: isMoving)
        else { return nil }
        // From 5 on, a photo is turned on its side.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    private static func encoded(_ image: CGImage) -> Data? {
        let isOpaque = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let type = isOpaque ? UTType.jpeg : .png
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
