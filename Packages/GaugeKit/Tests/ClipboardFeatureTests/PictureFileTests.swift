import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ClipboardFeature

/// Pins what is taken out of a page's picture before macOS reads it.
@Suite struct PictureFileTests {
    private typealias Look = MadeUpPicture.Look

    private let sound = MadeUpPNG(MadeUpPicture.data(90, 60, hasAlpha: true))

    private func names(_ data: Data?) -> [String]? { data.map { MadeUpPNG($0).names } }

    /// The processor's time on this thread, so a busy Mac doesn't matter.
    private func seconds(_ body: () throws -> Void) rethrows -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try body()
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
    }

    /// Each is small in the file and large once it is unpacked.
    @Test(arguments: ["iTXt", "zTXt", "iCCP"])
    func manyPackedTextsTakeNoTime(_ name: String) throws {
        var png = sound
        png.insert(MadeUpPNG.packed(name, bytes: 7_000_000), count: 200)
        let data = png.data
        #expect(data.count > 1_000_000)
        let time = try seconds {
            let small = try #require(PreviewPictures.small(data))
            #expect(MadeUpPicture.look(at: small) == Look("public.png", 90, 60))
        }
        #expect(time < 0.5, "\(time)")
        // An icon can have one inside.
        let iconTime = try seconds {
            let small = try #require(PreviewPictures.small(MadeUpPicture.icon(holding: data)))
            #expect(MadeUpPicture.look(at: small) == Look("public.png", 90, 60))
        }
        #expect(iconTime < 0.5, "\(iconTime)")
    }

    @Test func onlyWhatMakesThePictureIsKept() throws {
        var png = sound
        for name in ["iTXt", "zTXt", "iCCP"] { png.insert(MadeUpPNG.packed(name, bytes: 10)) }
        for name in ["tEXt", "eXIf", "acTL", "abcd", "ABCD"] {
            png.insert(.init(name: name, content: Data([1, 2, 3])))
        }
        png.insert(.init(name: "gAMA", content: Data([0, 0, 0xB1, 0x8F])))
        png.insert(.init(name: "gAMA", content: Data([0, 0, 0, 1])))
        // What comes after the end isn't read either.
        let cleaned = try #require(PictureFile.cleaned(png.data + Data(repeating: 7, count: 100)))
        let kept = MadeUpPNG(cleaned)
        #expect(Set(kept.names).isSubset(of: ["IHDR", "iCCP", "sRGB", "gAMA", "cHRM", "IDAT", "IEND"]))
        #expect(kept.names.first == "IHDR" && kept.names.last == "IEND")
        let gammas = kept.chunks.filter { $0.name == "gAMA" }.map(\.content)
        #expect(gammas.count == 1)
        #expect(kept.data == cleaned)
        #expect(MadeUpPicture.look(at: cleaned) == Look("public.png", 90, 60))
    }

    /// A picture with a palette needs it, and what of it is transparent.
    @Test func aPaletteIsKept() throws {
        var png = MadeUpPNG(Data())
        let header = Data([0, 0, 0, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0])
        let pixel = Data([0x78, 0x01, 0x01, 2, 0, 0xFD, 0xFF, 0, 0, 0, 2, 0, 1])
        png.chunks = [
            .init(name: "IHDR", content: header), .init(name: "PLTE", content: Data([255, 0, 0])),
            .init(name: "tRNS", content: Data([128])), .init(name: "IDAT", content: pixel),
            .init(name: "IEND", content: Data()),
        ]
        #expect(PictureFile.cleaned(png.data) == png.data)
        let small = try #require(PreviewPictures.small(png.data))
        #expect(MadeUpPicture.look(at: small) == Look("public.png", 1, 1))
    }

    /// Nothing outside the file is ever read, whatever a length says.
    @Test func wrongLengthsAreRefused() throws {
        let data = sound.data
        for count in [0, 7, 8, 11, 12, 19, 20, 30, data.count - 13, data.count - 12, data.count - 1] {
            #expect(PreviewPictures.small(data.prefix(count)) == nil, "\(count)")
        }
        for name in ["IHDR", "IDAT", "IEND", "tEXt"] {
            for claimed: UInt32 in [0xFFFF_FFFF, 0xFFFF_FFF4, 0x8000_0000, 0x7FFF_FFFF, UInt32(data.count)] {
                var png = sound
                if name == "tEXt" { png.insert(.init(name: name, content: Data([1]))) }
                for place in png.chunks.indices where png.chunks[place].name == name {
                    png.chunks[place].claimed = claimed
                }
                #expect(PictureFile.cleaned(png.data) == nil, "\(name) \(claimed)")
            }
        }
        for (name, length) in [("PLTE", 769), ("tRNS", 257), ("gAMA", 5), ("sRGB", 2), ("cHRM", 33)] {
            var png = sound
            png.chunks.removeAll { $0.name == name }
            png.insert(.init(name: name, content: Data(count: length)))
            #expect(PictureFile.cleaned(png.data) == nil, "\(name)")
        }
        // A piece of a larger file starts at another place.
        #expect(PictureFile.cleaned((Data([1, 2, 3]) + data).dropFirst(3)) != nil)
    }

    @Test func anIconIsCleanedToo() throws {
        var png = sound
        png.insert(MadeUpPNG.packed("zTXt", bytes: 10))
        let icon = MadeUpPicture.icon(holding: png.data)
        let cleaned = try #require(PictureFile.cleaned(icon))
        #expect(cleaned.range(of: Data("zTXt".utf8)) == nil && cleaned.count < icon.count)
        #expect(MadeUpPicture.look(at: cleaned) == Look("com.microsoft.ico", 90, 60))
        // Those of ImageIO have plain pixels or a PNG, and several sizes.
        for side in [16, 64, 256] {
            let icon = MadeUpPicture.data(side, side, type: .ico, frames: 3)
            let cleaned = try #require(PictureFile.cleaned(icon))
            #expect(MadeUpPicture.look(at: cleaned)?.width == side)
        }
    }

    /// The place of each size and its length are numbers that anyone can write there.
    @Test func wrongPlacesInAnIconAreRefused() {
        let sound = MadeUpPicture.icon(holding: self.sound.data)
        func icon(_ changes: [Int: UInt8]) -> Data {
            var icon = sound
            for (place, byte) in changes { icon[place] = byte }
            return icon
        }
        #expect(PictureFile.cleaned(sound) != nil)
        for count in [4, 5, 6, 21, 22, 40, sound.count - 1] {
            #expect(PictureFile.cleaned(sound.prefix(count)) == nil, "\(count)")
        }
        // None, more than there are, a length or a place beyond the end, and one in the list itself.
        for changes: [Int: UInt8] in [
            [4: 0], [4: 2], [5: 255], [17: 255], [16: 255], [21: 255], [20: 255], [18: 0], [14: 0, 15: 0],
        ] {
            #expect(PreviewPictures.small(icon(changes)) == nil, "\(changes)")
        }
    }

    /// Each size could be the whole file once more.
    @Test func sizesThatOverlapAreRefused() {
        let picture = sound.data
        let count = 30
        var icon = Data([0, 0, 1, 0, UInt8(count), 0])
        for _ in 0..<count {
            icon.append(Data([64, 64, 0, 0, 1, 0, 32, 0]))
            for number in [UInt32(picture.count), UInt32(6 + 16 * count)] {
                withUnsafeBytes(of: number.littleEndian) { icon.append(contentsOf: $0) }
            }
        }
        #expect(PictureFile.cleaned(icon + picture) == nil)
    }

    @Test func otherKindsArentCleaned() {
        for type in [UTType.gif, .tiff, .bmp] {
            #expect(PictureFile.cleaned(MadeUpPicture.data(50, 50, type: type)) == nil)
        }
        #expect(PictureFile.cleaned(Data()) == nil)
    }

    /// Phones put a second one behind the first, such as how bright each place is. macOS then gives it an alpha
    /// channel that nothing uses.
    @Test func aPhotoWithASecondPictureIsSavedAsJPEG() throws {
        let data = MadeUpPicture.withSecond(MadeUpPicture.data(1_200, 800, type: .jpeg))
        let small = try #require(PreviewPictures.small(data))
        #expect(MadeUpPicture.look(at: small) == Look("public.jpeg", 900, 600))
    }
}

extension MadeUpPicture {
    /// `jpeg` with itself behind it, and the list that says so (Multi-Picture Format).
    static func withSecond(_ jpeg: Data) -> Data {
        func short(_ number: Int) -> [UInt8] { [UInt8(number >> 8 & 255), UInt8(number & 255)] }
        func long(_ number: Int) -> [UInt8] { short(number >> 16) + short(number) }
        func list(_ first: Int, _ second: Int) -> [UInt8] {
            var list: [UInt8] = Array("MPF\0MM\0*".utf8) + long(8) + short(3)
            list += short(0xB000) + short(7) + long(4) + Array("0100".utf8)
            list += short(0xB001) + short(4) + long(1) + long(2)
            list += short(0xB002) + short(7) + long(32) + long(50) + long(0)
            list += long(0x2003_0000) + long(first) + long(0) + long(0)
            list += long(0) + long(jpeg.count) + long(second) + long(0)
            return [0xFF, 0xE2] + short(list.count + 2) + list
        }
        let segment = list(0, 0).count
        let first = jpeg.count + segment
        // The second one's place counts from the list's own start, which is 10 bytes into the file.
        return jpeg.prefix(2) + Data(list(first, first - 10)) + jpeg.dropFirst(2) + jpeg
    }
}
