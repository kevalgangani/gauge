import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the picture of a page small enough to keep. Anyone can have made it.
enum PreviewPictures {
    /// The most room a picture may take in memory, in bytes: a small file can be a huge picture.
    private static let mostBytes = 128_000_000.0
    /// The most sizes of an icon that are looked at.
    private static let mostSizes = 32
    private static let quality = 0.8

    /// Those that pages use, and that are pixels and nothing else. ImageIO also reads PDF, raw photos, and TIFF, which
    /// packs huge pictures into small files.
    private static let types: Set<String> = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, UTType.webP.identifier,
        UTType.heic.identifier, UTType.heif.identifier, UTType.ico.identifier, "public.avif",
    ]

    /// `data` as a JPEG of at most `width` pixels, or as a PNG when it has transparency, and with nothing of what else
    /// was in the file. Nil when it is no picture or too large. A very tall one gets narrower than `width`.
    static func small(_ data: Data, width: Int = 900) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?, types.contains(type),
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

    /// Whether a picture of that many pixels, with `depth` bits for each color, is small enough to be read. All of the
    /// types above say how deep they are (checked on macOS 27.3), so one that doesn't isn't to be trusted.
    static func fits(width: Double, height: Double, depth: Double?) -> Bool {
        guard let depth, (1...16).contains(depth) else { return false }
        return width * height * 4 * max(1, depth / 8) <= mostBytes
    }

    /// The picture to take, and its size as it is shown. An icon has several sizes; of any other file it is the one
    /// that counts as the first. Nil when that one is too large.
    private static func largest(in source: CGImageSource, isIcon: Bool) -> (index: Int, size: CGSize)? {
        let first = CGImageSourceGetPrimaryImageIndex(source)
        let indices = isIcon ? Array(0..<min(mostSizes, CGImageSourceGetCount(source))) : [first]
        return indices.compactMap { index in size(at: index, in: source).map { (index, $0) } }
            .max { $0.1.width < $1.1.width }
    }

    private static func size(at index: Int, in source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double, width >= 1,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, height >= 1,
            fits(width: width, height: height, depth: properties[kCGImagePropertyDepth] as? Double)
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
