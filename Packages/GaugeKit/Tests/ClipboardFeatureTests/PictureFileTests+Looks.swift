import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ClipboardFeature

/// Pins that a picture still looks as it did: its colors, which side is up, and the older kinds of icon.
extension PictureFileTests {
    /// The color in the middle of `data`, in Display P3.
    private func color(_ data: Data) throws -> [Int] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var pixel: [UInt8] = [0, 0, 0, 0]
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel.prefix(3).map { Int($0) }
    }

    /// The name of the color space in `data`, which one of macOS's own has.
    private func space(_ data: Data) -> String? {
        let source = CGImageSourceCreateWithData(data as CFData, nil)
        return source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }?.colorSpace?.name as String?
    }

    /// A PNG of one color with `profile`.
    private func picture(_ color: [UInt8], profile: Data) throws -> MadeUpPNG {
        var png = MadeUpPNG(Data())
        let row = Data([0]) + Data(repeatElement(color, count: 4).joined())
        let header = Data([0, 0, 0, 4, 0, 0, 0, 4, 8, 2, 0, 0, 0])
        png.chunks = [
            .init(name: "IHDR", content: header),
            .init(name: "iCCP", content: Data("x\0\0".utf8) + MadeUpPNG.pack(profile)),
            .init(name: "IDAT", content: MadeUpPNG.pack(Data(repeatElement(row, count: 4).joined()))),
            .init(name: "IEND", content: Data()),
        ]
        return png
    }

    @Test func wideColorsStayAsTheyWere() throws {
        let profile = try #require(CGColorSpace(name: CGColorSpace.displayP3)?.copyICCData()) as Data
        for expected: [UInt8] in [[255, 0, 0], [20, 230, 60], [120, 120, 120]] {
            let small = try #require(PreviewPictures.small(picture(expected, profile: profile).data))
            for (found, expected) in zip(try color(small), expected) { #expect(abs(found - Int(expected)) <= 4) }
        }
    }

    /// A profile is from the page too, and can be large. What is saved has one of macOS's own.
    @Test func thePagesProfileIsNotSaved() throws {
        var profile = try #require(CGColorSpace(name: CGColorSpace.displayP3)?.copyICCData()) as Data
        // Its first color, a little less red.
        let tag = try #require(profile.range(of: Data("rXYZ".utf8)))
        let place = profile[tag.upperBound..<tag.upperBound + 4].reduce(0) { $0 << 8 | Int($1) }
        profile[place + 10] ^= 0x10
        let data = try picture([200, 40, 40], profile: profile).data
        #expect(space(data) == nil)
        let small = try #require(PreviewPictures.small(data))
        #expect(space(small) == CGColorSpace.displayP3 as String)
        for (found, expected) in zip(try color(small), try color(data)) { #expect(abs(found - expected) <= 4) }
    }

    /// A gray picture can't have the colors of others.
    @Test func aGrayPictureWithALongProfileIsShown() throws {
        var profile = try #require(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)?.copyICCData()) as Data
        profile.append(Data(count: 3_100_000))
        withUnsafeBytes(of: UInt32(profile.count).bigEndian) { profile.replaceSubrange(0..<4, with: $0) }
        var png = try picture([120], profile: profile)
        png.chunks[0].content[9] = 0
        let space = try #require(CGColorSpace(iccData: profile as CFData))
        let context = try #require(
            CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: [120 / 255, 1])))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let jpeg = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(target) && jpeg.length > 3_000_000)
        for data in [png.data, jpeg as Data] {
            let small = try #require(PreviewPictures.small(data))
            #expect(MadeUpPicture.look(at: small) == .init("public.jpeg", 4, 4) && small.count < 20_000)
            for found in try color(small) { #expect(abs(found - 120) <= 4) }
        }
    }

    /// Without it the picture is still worth showing.
    @Test func aLongProfileIsLeftOut() throws {
        var png = try picture([9, 9, 9], profile: Data())
        for (length, isKept) in [(65_536, true), (65_537, false)] {
            png.chunks[1].content = Data(repeating: 7, count: length)
            let cleaned = try #require(PictureFile.cleaned(png.data))
            #expect(MadeUpPNG(cleaned).names.contains("iCCP") == isKept)
            #expect(PreviewPictures.small(png.data) != nil)
        }
    }

    /// Of what a camera wrote down, only which side is up is kept.
    @Test(arguments: [false, true]) func whichSideIsUpIsKept(_ isLittle: Bool) throws {
        func bytes(_ number: Int, _ count: Int) -> Data {
            let bytes = (0..<count).map { UInt8(number >> (8 * $0) & 255) }
            return Data(isLittle ? bytes : bytes.reversed())
        }
        func exif(_ side: Int, entries: Int = 2) -> Data {
            var exif = Data((isLittle ? "II" : "MM").utf8) + bytes(42, 2) + bytes(8, 4) + bytes(entries, 2)
            // A maker's name, which is somewhere else, and the side.
            exif += bytes(0x10F, 2) + bytes(2, 2) + bytes(7, 4) + bytes(38, 4)
            exif += bytes(0x112, 2) + bytes(3, 2) + bytes(1, 4) + bytes(side, 2) + bytes(0, 2)
            return exif + bytes(0, 4) + Data("Secret\0".utf8)
        }
        func look(_ content: Data) throws -> MadeUpPicture.Look? {
            var png = MadeUpPNG(MadeUpPicture.data(90, 60))
            png.chunks.removeAll { $0.name == "eXIf" }
            png.insert(.init(name: "eXIf", content: content))
            let cleaned = try #require(PictureFile.cleaned(png.data))
            #expect(cleaned.range(of: Data("Secret".utf8)) == nil)
            return MadeUpPicture.look(at: try #require(PreviewPictures.small(png.data)))
        }
        for side in 1...8 {
            let isTurned = side >= 5
            #expect(try look(exif(side)) == .init("public.jpeg", isTurned ? 60 : 90, isTurned ? 90 : 60), "\(side)")
        }
        // What makes no sense is left out.
        let sound = exif(6)
        let cut = [0, 7, 20, 33].map { sound.prefix($0) }
        for wrong in [exif(0), exif(9), exif(6, entries: 1)] + cut {
            #expect(try look(wrong) == .init("public.jpeg", 90, 60), "\(wrong.count)")
        }
        #expect(try look(exif(6, entries: 65_535)) == .init("public.jpeg", 60, 90))
    }

    /// An icon's plain pixels, with a description of `header` bytes that says how they are packed.
    private func icon(_ header: Int, packing: UInt32 = 0, _ pixels: Data) -> Data {
        var numbers: [UInt32] = [UInt32(header), 64, 128, 1 | 32 << 16, packing, UInt32(pixels.count), 0, 0, 0, 0]
        if header > 40 { numbers += [0xFF0000, 0xFF00, 0xFF, 0xFF00_0000, 0x7352_4742] }
        numbers += Array(repeating: 0, count: header / 4 - numbers.count)
        let description = numbers.reduce(into: Data()) { data, number in
            withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
        return MadeUpPicture.icon(holding: description + pixels)
    }

    @Test(arguments: [40, 108, 124]) func plainPixelsOfAnIconAreRead(_ header: Int) throws {
        // Blue, green, red and how opaque; then which are seen at all.
        let pixels = Data(repeatElement([0, 0, 200, 255], count: 64 * 64).joined()) + Data(count: 64 * 8)
        let small = try #require(PreviewPictures.small(icon(header, pixels)))
        #expect(MadeUpPicture.look(at: small) == .init("public.png", 64, 64))
        let found = try color(small)
        #expect(found[0] > 150 && found[1] < 70 && found[2] < 70)
    }

    /// Their description can say that they are a whole PNG, with all that it can have in it.
    @Test(arguments: [40, 108, 124]) func aPictureAmongPlainPixelsIsRefused(_ header: Int) {
        let png = MadeUpPicture.data(16, 16)
        #expect(PreviewPictures.small(icon(header, packing: 5, png)) == nil)
        #expect(PreviewPictures.small(icon(header, packing: 4, MadeUpPicture.data(16, 16, type: .jpeg))) == nil)
    }
}
