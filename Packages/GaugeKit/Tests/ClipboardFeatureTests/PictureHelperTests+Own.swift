import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import ClipboardFeature

/// Which pictures Gauge decodes itself: a JPEG with few notes, and what is left of a PNG without all but the picture.
/// Any other goes to the helper, however small it is.
extension PictureHelperTests {
    /// How often the helper is started for a card with the picture `data`.
    private func starts(for data: Data) async throws -> Int {
        var starts = 0
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(40, 20), "answer")
            let thumbnails = Thumbnails(helper: PictureHelper(program: folder.program)) { _ in data }
            let picture = await thumbnails.picture(1, side: 25, scale: 2)
            starts = folder.starts
            // Made by the script, or from the data.
            if let picture { #expect(picture.width == (starts == 0 ? 50 : 40)) }
        }
        return starts
    }

    /// What ImageIO finds in the data decides, and not a name.
    @Test(arguments: [
        ("public.jpeg", 0), ("public.png", 0), ("public.tiff", 1), ("com.compuserve.gif", 1),
        ("com.microsoft.bmp", 1),
    ]) func onlyAJPEGOrPNGIsDecodedInGauge(_ type: String, _ count: Int) async throws {
        #expect(try await starts(for: Self.picture(50, 50, type: type)) == count)
    }

    @Test func whatIsNoPictureStartsNothing() async throws {
        #expect(try await starts(for: Data("no picture".utf8)) == 0)
    }

    @Test func aPreviewsPictureGoesToItAsWell() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(40, 20), "answer")
            try folder.save(Self.webP, "preview.png")
            let thumbnails = Thumbnails(helper: PictureHelper(program: folder.program)) { _ in nil }
            let file = folder.url.appending(path: "preview.png")
            // The second time it is kept, as any other.
            for _ in 0..<2 {
                let picture = await thumbnails.picture(
                    at: file, of: 1, covering: CGSize(width: 20, height: 10), scale: 2)
                #expect(picture?.width == 40)
                #expect(folder.starts == 1)
            }
        }
    }

    // MARK: What is in the files

    private static func chunk(_ name: String, _ numbers: [UInt32]) -> MadeUpPNG.Chunk {
        let bytes = numbers.flatMap { number in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: number >> $0) } }
        return MadeUpPNG.Chunk(name: name, content: Data(bytes))
    }

    /// ImageIO puts their frames together, with up to 16 bytes for each pixel, and refuses those with no frames. What
    /// is left of them in Gauge is the one picture.
    @Test(arguments: [UInt32(0), 1, 2]) func anAnimatedPNGIsAStillOneInGauge(_ frames: UInt32) async throws {
        var png = MadeUpPNG(try Self.picture(50, 50))
        png.insert(Self.chunk("acTL", [frames, 0]))
        // Its number, size and place, and how long it is shown.
        png.insert(Self.chunk("fcTL", [0, 50, 50, 0, 0, 0x0001_000A]))
        #expect(try await starts(for: png.data) == 0)
        let source = try #require(CopiedPicture.cleanedPNG(png.data))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let about = try #require(properties[kCGImagePropertyPNGDictionary] as? [CFString: Any])
        #expect(about[kCGImagePropertyAPNGDelayTime] == nil)
    }

    /// One that breaks off, and one of which nobody knows what it would take.
    @Test func aPNGThatCantBeCleanedOrHasNoSizeGoesToIt() async throws {
        #expect(try await starts(for: try Self.picture(50, 50).dropLast(12)) == 1)
        var png = MadeUpPNG(try Self.picture(50, 50))
        png.chunks[0] = Self.chunk("IHDR", [60_000_000, 50])
        png.chunks[0].content += Data([8, 0, 0, 0, 0])
        #expect(try await starts(for: png.data) == 1)
    }

    @Test func aJPEGWithManyNotesGoesToIt() async throws {
        #expect(try await starts(for: try #require(PackedPicture.jpeg(words: 2_000))) == 0)
        #expect(try await starts(for: try #require(PackedPicture.jpeg(words: 20_000))) == 1)
    }

    @Test func aJPEGIsLookedThroughToItsPicture() throws {
        let data = try Self.picture(50, 50, type: "public.jpeg")
        func part(_ kind: UInt8, _ count: Int, _ name: String = "") -> Data {
            Data([0xFF, kind, UInt8((count + 2) >> 8), UInt8((count + 2) & 255)]) + Data(name.utf8)
                + Data(count: count - name.utf8.count)
        }
        func many(_ name: String) -> Data { (0..<9).reduce(Data()) { all, _ in all + part(0xE2, 65_000, name) } }
        func with(_ parts: Data...) -> Bool {
            CopiedPicture.hasFewNotes(data.prefix(2) + parts.reduce(Data(), +) + data.dropFirst(2))
        }
        #expect(with())
        #expect(with(part(0xE1, 65_000), part(0xED, 65_000)))
        let most = [0xE1, 0xED, 0xFE, 0xE1].reduce(Data()) { $0 + part($1, 65_000) }
        #expect(with(most) && !with(most, part(0xE1, 9_000)))
        // A profile for printing, and something else in its place.
        #expect(with(many("ICC_PROFILE\0")) && !with(many("MPF\0")))
        // Something between two parts, a length that is none, and an end in the middle.
        #expect(!with(Data([0])) && !with(Data([0xFF, 0xFF])) && !with(Data([0xFF, 0xE1, 0, 1])))
        #expect(!CopiedPicture.hasFewNotes(data.prefix(30)) && !CopiedPicture.hasFewNotes(Data()))
        // The same in the middle of other data.
        #expect(CopiedPicture.hasFewNotes((Data([1, 2, 3]) + data).dropFirst(3)))
    }
}
