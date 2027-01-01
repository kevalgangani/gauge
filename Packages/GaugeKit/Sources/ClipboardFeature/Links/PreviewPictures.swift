import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the picture of a page small enough to keep. Anyone can have made it, so ``PictureHelper/preview(of:width:)``
/// decides in which process that is done.
enum PreviewPictures {
    /// The most room a picture may take in memory, in bytes, as ``fits(width:height:depth:isMoving:)`` counts it: a
    /// small file can be a huge picture. That is an estimate, as what ImageIO really takes depends on the kind.
    /// Measured at this limit on macOS 27.3, it was 140 MB for a lossless WebP, 75 MB for other WebP, moving or not,
    /// 72 MB for an ICO, 56 MB for a PNG of 16 bits, 43 MB for a moving GIF or PNG, 19 MB for a PNG of 8 bits and
    /// 15 MB for a JPEG.
    private static let mostBytes = 64_000_000.0
    /// The most sizes of an icon that are looked at.
    private static let mostSizes = 32
    private static let quality = 0.8
    /// The longest color profile that is used, in bytes. Those of printing have up to about 3 MB. One of 7.5 MB took
    /// 130 MB of memory.
    private static let longestProfile = 3_000_000

    /// Those that pages use, and that are pixels and nothing else. ImageIO also reads PDF, raw photos, and TIFF, which
    /// packs huge pictures into small files. HEIC and AVIF aren't among them: their container can hold a picture far
    /// larger than it says, and ImageIO finds out only while it reads that.
    private static let types: Set<String> = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, UTType.webP.identifier,
        UTType.ico.identifier,
    ]

    /// `data` as a JPEG of at most `width` pixels, or as a PNG when it has transparency, and with nothing of what else
    /// was in the file. Nil when it is no picture or too large. A very tall one gets narrower than `width`.
    ///
    /// Only for the helper: what ``PictureFile`` can't clean is read with all that is in it, unless it is a PNG or an
    /// icon, which is broken then.
    static func small(_ data: Data, width: Int = 900) -> Data? {
        if let cleaned = PictureFile.cleaned(data) { return small(cleaned: cleaned, width: width) }
        return isForHelper(data) ? small(cleaned: data, width: width) : nil
    }

    /// Whether ``small(_:width:)`` may make something of `data`, which ``PictureFile`` can't clean. ImageIO is asked
    /// only for the type.
    static func isForHelper(_ data: Data) -> Bool {
        guard !data.starts(with: PictureFile.pngStart), !data.starts(with: PictureFile.iconStart) else { return false }
        return PictureDecoder.source(data).map { types.contains($0.type) } ?? false
    }

    /// The same of what ``PictureFile`` has cleaned.
    static func small(cleaned data: Data, width: Int) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?, types.contains(type), isCleaned(data, type),
            let (index, size) = largest(in: source, isIcon: type == UTType.ico.identifier)
        else { return nil }
        let scale = min(1, Double(width) / size.width, Double(2 * width) / size.height)
        let side = max(1, (max(size.width, size.height) * scale).rounded())
        let thumbnail: [CFString: Any] = [
            // Never the small one that some files have with them, which can show something else.
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, thumbnail as CFDictionary).flatMap { image in
            // A photo with a second picture in its file, as phones make them, comes with an alpha channel that it
            // doesn't have.
            encoded(image, isOpaque: type == UTType.jpeg.identifier || Self.isOpaque(image))
        }
    }

    /// Whether ``PictureFile`` saw the same in `data` as ImageIO: a PNG or an icon that it took for something else
    /// still has everything in it.
    private static func isCleaned(_ data: Data, _ type: String) -> Bool {
        switch type {
        case UTType.png.identifier: data.starts(with: PictureFile.pngStart)
        case UTType.ico.identifier: data.starts(with: PictureFile.iconStart)
        default: true
        }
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

    private static func isOpaque(_ image: CGImage) -> Bool {
        [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    }

    /// `image` with a color profile of macOS's own. The one it came with is from the page, can take several megabytes,
    /// and would be saved with it.
    private static func inOwnColors(_ image: CGImage, isOpaque: Bool) -> CGImage? {
        if image.colorSpace?.name == CGColorSpace.sRGB { return image }
        if let profile = image.colorSpace?.copyICCData(), CFDataGetLength(profile) > longestProfile {
            // A gray picture can only have a gray one.
            let isGray = image.colorSpace?.model == .monochrome
            return CGColorSpace(name: isGray ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB)
                .flatMap(image.copy(colorSpace:))
        }
        let alpha = isOpaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: alpha.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// What another process made with ``small(_:width:)``, cleaned; nil when it isn't that. Whoever sent it has opened
    /// a stranger's file.
    static func checked(_ answer: Data, width: Int) -> Data? {
        guard !answer.starts(with: PictureFile.iconStart), answer.count <= mostBytes(ofWidth: width),
            let cleaned = PictureFile.cleaned(answer), let size = CopiedPicture.size(of: cleaned).size,
            size.width <= Double(width), size.height <= Double(2 * width)
        else { return nil }
        return cleaned
    }

    /// The most bytes such a picture has: what it takes with nothing saved, and some for its colors.
    static func mostBytes(ofWidth width: Int) -> Int { width * 2 * width * 4 + 1_000_000 }

    private static func encoded(_ image: CGImage, isOpaque: Bool) -> Data? {
        guard let image = inOwnColors(image, isOpaque: isOpaque) else { return nil }
        let type = isOpaque ? UTType.jpeg : .png
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
