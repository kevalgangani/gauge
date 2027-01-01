import CoreGraphics
import Foundation
import Testing

@testable import ClipboardFeature

/// Which pictures Gauge decodes itself: a JPEG and a still PNG. Any other goes to the helper, however small it is.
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

    // MARK: Animated PNGs

    /// What can be put into a PNG.
    enum Part {
        /// Says that it is animated, with so many frames.
        case animation(frames: UInt32)
        case frame(UInt32)
        /// The picture itself.
        case picture

        func data(_ width: UInt32, _ height: UInt32, picture: Data) -> Data {
            switch self {
            case .animation(let frames): PictureHelperTests.part("acTL", PictureHelperTests.bytes([frames, 0]))
            case .frame(let number):
                PictureHelperTests.part(
                    "fcTL", PictureHelperTests.bytes([number, width, height, 0, 0]) + Data([0, 1, 0, 10, 0, 0]))
            case .picture: picture
            }
        }
    }

    private static func bytes(_ numbers: [UInt32]) -> Data {
        Data(numbers.flatMap { number in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: number >> $0) } })
    }

    /// A part of a PNG, with its checksum.
    private static func part(_ name: String, _ content: Data) -> Data {
        let named = Data(name.utf8) + content
        var sum = UInt32.max
        for byte in named {
            sum ^= UInt32(byte)
            for _ in 0..<8 { sum = (sum >> 1) ^ (sum & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        return bytes([UInt32(content.count)]) + named + bytes([~sum])
    }

    /// A PNG of 50 x 50 with these parts. It says it is `width` wide.
    private static func png(_ parts: [Part], width: UInt32 = 50) throws -> Data {
        let still = try picture(50, 50)
        // The signature has 8 bytes, the header after it 25, and the end 12.
        let start = try #require(still.range(of: Data("IDAT".utf8))).lowerBound - 4
        let picture = still[start..<(still.count - 12)]
        let header = part("IHDR", bytes([width, 50]) + still[24..<29])
        return still.prefix(8) + header + parts.map { $0.data(50, 50, picture: picture) }.reduce(Data(), +)
            + still.suffix(12)
    }

    /// ImageIO puts their frames together, which takes up to 16 bytes for each pixel. One frame is enough for that.
    @Test(arguments: [
        [Part.animation(frames: 1), .frame(0), .picture], [.animation(frames: 1), .picture],
        [.frame(0), .animation(frames: 1), .picture], [.animation(frames: 1), .picture, .frame(0)],
        [.animation(frames: 1), .animation(frames: 1), .frame(0), .picture],
        [.animation(frames: 1), .animation(frames: 0), .frame(0), .picture],
    ]) func anAnimatedPNGGoesToIt(_ parts: [Part]) async throws {
        #expect(try await starts(for: Self.png(parts)) == 1)
    }

    /// ImageIO takes the first two for still, and can't open the others.
    @Test(arguments: [
        ([Part.picture], 0), ([.frame(0), .picture], 0), ([.animation(frames: 0), .frame(0), .picture], 1),
        ([.frame(0), .picture, .animation(frames: 1)], 1),
    ]) func onlyAPNGThatIsStillForSureIsDecodedInGauge(_ parts: [Part], _ count: Int) async throws {
        #expect(try await starts(for: Self.png(parts)) == count)
    }

    /// Nobody knows what it would take.
    @Test func oneWithoutASizeGoesToIt() async throws {
        let data = try Self.png([.picture], width: 60_000_000)
        let found = try #require(PictureDecoder.source(data))
        #expect(found.type == "public.png")
        #expect(!PictureDecoder.isOwn(found.source, found.type))
        #expect(try await starts(for: data) == 1)
    }
}
