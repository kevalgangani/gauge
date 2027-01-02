import CoreGraphics
import Foundation
import GaugeTestSupport
import ImageIO
import Testing
import UniformTypeIdentifiers
import os

@testable import CopyTextFeature

/// How a picture is opened for a search, and for Copy Text.
extension TextReadingHelperTests {
    private func save(_ width: Int, _ height: Int, orientation: Int? = nil, in folder: URL, gray: CGFloat = 0) throws
        -> URL
    {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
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

    /// Some small files hold a huge picture, and say another size. Copy Text opens what it took itself.
    @Test func openingAPictureForASearchIsWatched() async throws {
        try await inFolder { folder in
            let file = try save(400, 300, in: folder)
            for (purpose, isWatched) in [(TextReadingHelper.Purpose.searching, true), (.copying, false)] {
                let calls = OSAllocatedUnfairLock(initialState: 0)
                _ = TextReadingHelper.reply(to: file.path, [], for: purpose, mostMemory: 1) {
                    calls.withLock { $0 += 1 }
                }
                if isWatched { _ = await waitUntil { calls.withLock { $0 } == 1 } }
                #expect(calls.withLock { $0 } == (isWatched ? 1 : 0))
            }
        }
    }

    /// Otherwise that happens later, when nobody watches the memory.
    @Test func aPictureForASearchIsDecodedAtOnce() async throws {
        try await inFolder { folder in
            let file = try save(400, 300, in: folder, gray: 1)
            let picture = try #require(TextReadingHelper.picture(file, for: .searching))
            // What is decoded only now finds nothing.
            let handle = try FileHandle(forWritingTo: file)
            let length = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: Data(count: Int(length)))
            try handle.close()
            let context = try #require(
                CGContext(
                    data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 400,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 400, height: 300))
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            #expect(pixels[150 * 400 + 200] > 200)
        }
    }
}
