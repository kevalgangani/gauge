import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import CopyTextFeature

/// How a picture is opened for a search, and for Copy Text.
extension TextReadingHelperTests {
    private func save(_ width: Int, _ height: Int, orientation: Int? = nil, in folder: URL) throws -> URL {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let file = folder.appending(path: "a.png")
        let target = try #require(
            CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(target, try #require(context.makeImage()), properties)
        try #require(CGImageDestinationFinalize(target))
        return file
    }

    /// A whole display is read as it is, as large as they come.
    @Test func anAreaOfADisplayKeepsItsSize() async throws {
        try await inFolder { folder in
            let image = try #require(TextReadingHelper.picture(try save(7_680, 4_320, in: folder), for: .searching))
            #expect(image.width == 7_680 && image.height == 4_320)
        }
    }

    @Test func aHugePictureIsReadSmaller() async throws {
        try await inFolder { folder in
            let image = try #require(TextReadingHelper.picture(try save(16_000, 5_000, in: folder), for: .searching))
            #expect(image.width * image.height <= TextReadingHelper.largest)
            #expect(image.width * image.height > TextReadingHelper.largest * 9 / 10)
            #expect(abs(Double(image.width) / Double(image.height) - 3.2) < 0.01)
            // Copy Text opens what it took as it is.
            let whole = TextReadingHelper.picture(folder.appending(path: "a.png"), for: .copying)
            #expect(whole?.width == 16_000)
        }
    }

    /// A photo from a phone is saved on its side, with a note how it is held.
    @Test func aTurnedPictureIsReadUpright() async throws {
        try await inFolder { folder in
            let file = try save(60, 40, orientation: 6, in: folder)
            let image = try #require(TextReadingHelper.picture(file, for: .searching))
            #expect(image.width == 40 && image.height == 60)
        }
    }
}
