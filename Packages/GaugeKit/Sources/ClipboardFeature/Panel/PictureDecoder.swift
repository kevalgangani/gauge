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
    /// What a picture says about itself.
    private struct About {
        let size: CGSize
        let isInterlaced: Bool
        /// Whether it is a PNG with frames, also when it has only one.
        let isAnimated: Bool
    }

    /// What `data` is, whatever it was called when it was copied; nil when it is no picture.
    static func source(_ data: Data) -> (source: CGImageSource, type: String)? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            let type = CGImageSourceGetType(source) as String?
        else { return nil }
        return (source, type)
    }

    /// Whether Gauge may make the picture small itself. What doesn't say enough about itself isn't for Gauge.
    static func isOwn(_ source: CGImageSource, _ type: String) -> Bool {
        guard let about = about(source), !about.isAnimated else { return false }
        return canDecode(type, about.size, isInterlaced: about.isInterlaced)
    }

    /// Whether Gauge itself may make a picture of `size` small that isn't animated. Only types whose memory was
    /// measured are here, each with the limit of its kind of color that takes most: just below it, a PNG took up to
    /// 247 MB and a JPEG 122.
    ///
    /// All others go to the helper at any size. A tiny file can hold a huge picture, and ImageIO doesn't always say
    /// what it takes: a TIFF can have any number of channels, and in a HEIC a small picture can be made of huge parts.
    static func canDecode(_ type: String, _ size: CGSize, isInterlaced: Bool) -> Bool {
        let pixels = size.width * size.height
        switch type {
        // Always decoded a part at a time.
        case "public.jpeg": return pixels <= 250e6
        // One with a palette is decoded whole, with 4 bytes for each pixel, and an interlaced one with up to 8.
        case "public.png": return pixels <= (isInterlaced ? 30e6 : 60e6)
        default: return false
        }
    }

    /// The picture made small, whatever that takes; nil when it can't be opened.
    static func decode(_ source: CGImageSource, _ wanted: PictureSize) -> CGImage? {
        about(source).flatMap { decode(source, longest: wanted.longest(of: $0.size)) }
    }

    /// What the picture says about itself, which is read without decoding it; nil when it has no size.
    private static func about(_ source: CGImageSource) -> About? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        return About(
            size: CGSize(width: width, height: height),
            isInterlaced: (png?[kCGImagePropertyPNGInterlaceType] as? Int ?? 0) != 0,
            // ImageIO gives a delay for each PNG that it puts together from frames, which takes up to 16 bytes for
            // each pixel, and for no other.
            isAnimated: png?[kCGImagePropertyAPNGDelayTime] != nil)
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
            CGImageSourceGetCount(source) == 1, let about = about(source), !about.isInterlaced,
            max(about.size.width, about.size.height) <= wanted.longest
        else { return nil }
        return CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
