import CoreGraphics
import Foundation
import ImageIO

/// JPEGs for the tests, made by macOS or byte by byte.
enum MadeUpJPEG {
    /// A part of `kind`, with its length.
    static func part(_ kind: UInt8, _ content: Data) -> Data {
        let length = content.count + 2
        return Data([0xFF, kind, UInt8(length >> 8), UInt8(length & 255)]) + content
    }

    /// What one of its parts is, and its content.
    struct Part: Equatable {
        let kind: UInt8
        let content: Data
    }

    /// The parts of `jpeg` before the packed pixels.
    static func parts(_ jpeg: Data) -> [Part] {
        let bytes = [UInt8](jpeg)
        var (parts, place): ([Part], Int) = ([], 2)
        while place + 4 <= bytes.count, bytes[place + 1] != 0xDA {
            let end = place + 2 + Int(bytes[place + 2]) << 8 + Int(bytes[place + 3])
            guard end <= bytes.count else { break }
            parts.append(Part(kind: bytes[place + 1], content: Data(bytes[place + 4..<end])))
            place = end
        }
        return parts
    }

    /// `jpeg` with `parts` right after its start.
    static func with(_ parts: Data, in jpeg: Data) -> Data { jpeg.prefix(2) + parts + jpeg.dropFirst(2) }

    /// Forty by thirty pixels that all differ, in the colors of `space`.
    static func data(_ space: String, side: Int = 1, isProgressive: Bool = false) -> Data? {
        guard let space = CGColorSpace(name: space as CFString) else { return nil }
        let count = space.model == .rgb ? 4 : space.numberOfComponents
        let alpha = space.model == .rgb ? CGImageAlphaInfo.noneSkipLast : .none
        let pixels = Data((0..<40 * 30 * count).map { UInt8(truncatingIfNeeded: $0 / 7 * ($0 % count + 1)) })
        guard let provider = CGDataProvider(data: pixels as CFData),
            let image = CGImage(
                width: 40, height: 30, bitsPerComponent: 8, bitsPerPixel: 8 * count, bytesPerRow: 40 * count,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: provider, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let data = NSMutableData()
        let target = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)
        let about: [CFString: Any] = [
            kCGImagePropertyOrientation: side,
            kCGImagePropertyJFIFDictionary: [kCGImagePropertyJFIFIsProgressive: isProgressive],
        ]
        guard let target else { return nil }
        CGImageDestinationAddImage(target, image, about as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    /// Gray squares of eight pixels side by side, every other one lighter, with a mark to start again after each. The
    /// pixels are packed `scans` times.
    static func squares(_ count: Int = 16, scans: Int = 1) -> Data {
        var data = Data([0xFF, 0xD8]) + part(0xDB, Data([0]) + Data(repeating: 8, count: 64))
        data += part(0xC0, Data([8, 0, 8, UInt8(count * 8 >> 8), UInt8(count * 8 & 255), 1, 1, 0x11, 0]))
        // Two codes for how light a square is, the same or by 6 bits, and one that says that nothing else is in it.
        data += part(0xC4, Data([0, 1, 1]) + Data(count: 14) + Data([0, 6]))
        data += part(0xC4, Data([0x10, 1]) + Data(count: 15) + Data([0]))
        data += part(0xDD, Data([0, 1]))
        for _ in 0..<scans {
            data += part(0xDA, Data([1, 1, 0, 0, 63, 0]))
            for number in 0..<count {
                if number > 0 { data += [0xFF, 0xD0 + UInt8((number - 1) % 8)] }
                data += number % 2 == 0 ? [0xBF, 0x7F] : [0x3F]
            }
        }
        return data + [0xFF, 0xD9]
    }

    /// The pixels as macOS draws them, turned as they are shown, in Display P3.
    static func drawn(_ data: Data) -> [UInt8]? {
        let about: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1_000,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, about as CFDictionary),
            let space = CGColorSpace(name: CGColorSpace.displayP3)
        else { return nil }
        // Its width comes first, as a turned picture can have the same pixels in other rows.
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context != nil
        }
        return isDrawn ? [UInt8(truncatingIfNeeded: image.width)] + pixels : nil
    }
}
