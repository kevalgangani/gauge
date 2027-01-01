import CoreGraphics
import Foundation
import ImageIO

/// How large a picture is wanted, in pixels.
struct PictureSize: Hashable, Sendable {
    /// What it is to fit into, or to fill.
    let room: CGSize
    let fills: Bool

    /// How long its longer side can be at most.
    var longest: CGFloat { max(room.width, room.height) * (fills ? 3 : 1) }

    /// How long the longer side of a picture of the size `whole` is to be.
    func longest(of whole: CGSize) -> CGFloat {
        guard fills else { return longest }
        let factor = max(room.width / whole.width, room.height / whole.height)
        // A very long one isn't made large to fill it.
        return min(max(whole.width, whole.height) * factor, longest).rounded(.up)
    }
}

/// Opens pictures that anybody may have made, and makes them small.
enum PictureDecoder {
    /// How many pixels a picture may have that Gauge decodes itself, by what it is. None takes more than some 250 MB.
    /// Their files don't lie about the size. In others, such as HEIC and AVIF, a small picture can be made of huge
    /// parts.
    ///
    /// ImageIO makes many of them small a part at a time, but decodes others whole, depending on their kind of color.
    /// So each has the limit of the kind that takes most, whatever it says it has.
    private static let most: [String: Double] = [
        // Always a part at a time.
        "public.jpeg": 250e6,
        // With a palette, 4 bytes for each pixel.
        "public.png": 60e6, "com.microsoft.bmp": 60e6,
        // Up to 8 bytes with all its frames and what they are drawn on.
        "com.compuserve.gif": 30e6,
        // With 32 bits for each color, 16 bytes.
        "public.tiff": 15e6,
    ]
    /// The same for an interlaced PNG, which takes up to 8 bytes for each pixel.
    private static let mostInterlaced = 30e6

    /// What `data` is, whatever it was called when it was copied; nil when it is no picture.
    static func source(_ data: Data) -> (source: CGImageSource, type: String)? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?
        else { return nil }
        return (source, type)
    }

    /// Whether Gauge may make the picture small itself.
    static func isOwn(_ source: CGImageSource, _ type: String) -> Bool {
        guard most[type] != nil else { return false }
        // One without a size is broken, which takes nothing to find out.
        guard let (size, isInterlaced) = size(of: source) else { return true }
        return canDecode(type, size, isInterlaced: isInterlaced)
    }

    /// The picture made small, whatever that takes; nil when it can't be opened.
    static func decode(_ source: CGImageSource, _ wanted: PictureSize) -> CGImage? {
        size(of: source).flatMap { decode(source, longest: wanted.longest(of: $0.size)) }
    }

    /// The size that the picture says it has, which is read without decoding it.
    private static func size(of source: CGImageSource) -> (size: CGSize, isInterlaced: Bool)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        return (CGSize(width: width, height: height), (png?[kCGImagePropertyPNGInterlaceType] as? Int ?? 0) != 0)
    }

    /// Whether making a picture of `size` small takes little enough memory. A tiny file can hold a huge one.
    static func canDecode(_ type: String, _ size: CGSize, isInterlaced: Bool) -> Bool {
        guard let most = most[type] else { return false }
        return size.width * size.height <= (isInterlaced ? min(most, mostInterlaced) : most)
    }

    /// The picture, upright and never larger than it is.
    private static func decode(_ source: CGImageSource, longest: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: Between two processes

    private static let answerType = "public.png"

    /// The most bytes an answer can have: what such a picture takes with nothing saved, and some for its colors.
    static func mostBytes(_ wanted: PictureSize) -> Int { Int(wanted.longest * wanted.longest) * 8 + 1_000_000 }

    /// A small picture as an answer to another process.
    static func answer(_ picture: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, answerType as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, picture, nil)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    /// The picture in an answer; nil when it isn't what was asked for. Whoever sent it has opened a stranger's file.
    static func picture(inAnswer data: Data, _ wanted: PictureSize) -> CGImage? {
        guard data.count <= mostBytes(wanted), let (source, type) = source(data), type == answerType,
            CGImageSourceGetCount(source) == 1, let (size, isInterlaced) = size(of: source), !isInterlaced,
            max(size.width, size.height) <= wanted.longest
        else { return nil }
        return CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
