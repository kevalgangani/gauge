import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import ClipboardFeature

/// Which pictures Gauge decodes itself: what is left of a JPEG or a PNG without all but the picture.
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
        let cleaned = try #require(PictureFile.cleaned(png.data))
        let source = try #require(CGImageSourceCreateWithData(cleaned as CFData, nil))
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

    /// What is left out can be anything. One that nobody can follow isn't cleaned.
    @Test func aJPEGIsCleanedOrGoesToIt() async throws {
        #expect(try await starts(for: try #require(PackedPicture.jpeg(words: 20_000))) == 0)
        #expect(try await starts(for: try Self.picture(50, 50, type: "public.jpeg").dropLast(2)) == 1)
    }

    // MARK: Previews of links

    /// The types that pages use besides those go to it, and what it sends is cleaned.
    @Test func aPreviewIsMadeByItWhenGaugeCant() async throws {
        let jpeg = try #require(PackedPicture.makerNote.data)
        try await Self.inFolder(#"echo "$*" >> arguments; cat > /dev/null; cat answer"#) { folder in
            try folder.save(jpeg, "answer")
            let helper = PictureHelper(program: folder.program)
            for data in [Self.webP, try Self.picture(50, 50, type: "com.compuserve.gif"), jpeg.dropLast(2)] {
                let preview = await helper.preview(of: data, width: 90)
                #expect(preview != nil && preview == PictureFile.cleaned(jpeg))
            }
            #expect(folder.text("arguments") == String(repeating: "--make-picture-small preview 90\n", count: 3))
            // Too wide for what was asked.
            #expect(await helper.preview(of: Self.webP, width: 20) == nil)
        }
    }

    @Test func otherPreviewsStartNothing() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(40, 20), "answer")
            let helper = PictureHelper(program: folder.program)
            for type in ["public.png", "public.jpeg", "com.microsoft.ico"] {
                #expect(await helper.preview(of: try Self.picture(64, 64, type: type), width: 90) != nil, "\(type)")
            }
            let broken = try Self.picture(64, 64).dropLast(12)
            let tiff = try Self.picture(64, 64, type: "public.tiff")
            for data in [Data("no picture".utf8), Data(), broken, tiff] {
                #expect(await helper.preview(of: data, width: 90) == nil)
            }
            #expect(folder.starts == 0)
        }
    }

    /// Anything else than a PNG or a JPEG of that size.
    @Test(arguments: ["gif", "large", "words"]) func aBadPreviewIsNone(_ kind: String) async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            let answer: Data
            switch kind {
            case "gif": answer = try Self.picture(40, 20, type: "com.compuserve.gif")
            case "large": answer = try Self.picture(40, 200)
            default: answer = Data("words".utf8)
            }
            try folder.save(answer, "answer")
            #expect(await PictureHelper(program: folder.program).preview(of: Self.webP, width: 90) == nil)
            #expect(folder.starts == 1)
        }
    }
}
