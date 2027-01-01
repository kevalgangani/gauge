import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ClipboardFeature

/// Pictures of one color for the tests of previews.
enum MadeUpPicture {
    struct Look: Equatable {
        var type: String
        var width: Int
        var height: Int

        init(_ type: String, _ width: Int, _ height: Int) {
            self.type = type
            self.width = width
            self.height = height
        }
    }

    static func data(
        _ width: Int, _ height: Int, type: UTType = .png, hasAlpha: Bool = false, orientation: Int = 1, frames: Int = 1
    ) -> Data {
        let alpha = hasAlpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        let data = NSMutableData()
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: alpha.rawValue)
        else { return Data() }
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: hasAlpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // ImageIO refuses a GIF by itself when its file is very small for its size.
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        for number in 0..<(type == .gif ? width * height / 200 : 0) {
            context.fill(CGRect(x: number * 7_919 % width, y: number * 104_729 % height, width: 5, height: 5))
        }
        guard let image = context.makeImage(),
            let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, frames, nil)
        else { return Data() }
        for _ in 0..<frames {
            CGImageDestinationAddImage(target, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        }
        return CGImageDestinationFinalize(target) ? data as Data : Data()
    }

    /// One with `bits` for each color, interlaced if it is a PNG.
    static func deep(_ width: Int, _ height: Int, bits: Int, type: UTType) -> Data {
        let order = bits == 32 ? CGBitmapInfo.byteOrder32Little : .byteOrder16Little
        let kind = bits == 32 ? CGBitmapInfo.floatComponents.rawValue : 0
        let info = CGImageAlphaInfo.noneSkipLast.rawValue | order.rawValue | kind
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0, space: space,
                bitmapInfo: info), let image = context.makeImage(),
            let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { return Data() }
        let interlaced = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGInterlaceType: 1]]
        let packed = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]]
        CGImageDestinationAddImage(target, image, (type == .png ? interlaced : packed) as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : Data()
    }

    /// An icon of 64 by 64 pixels with `picture` in it, which is usually a PNG.
    static func icon(holding picture: Data) -> Data {
        var icon = Data([0, 0, 1, 0, 1, 0, 64, 64, 0, 0, 1, 0, 32, 0])
        for number in [UInt32(picture.count), 22] {
            withUnsafeBytes(of: number.littleEndian) { icon.append(contentsOf: $0) }
        }
        return icon + picture
    }

    static func depth(of data: Data) -> Int? {
        let source = CGImageSourceCreateWithData(data as CFData, nil)
        let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
        return properties?[kCGImagePropertyDepth] as? Int
    }

    /// The type and the size of a picture.
    static func look(at data: Data) -> Look? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return Look(type as String, image.width, image.height)
    }
}

/// Pins what becomes of a picture from a page before it is saved.
@Suite struct PreviewPicturesTests {
    private typealias Look = MadeUpPicture.Look

    private func small(_ data: Data, width: Int = 900) throws -> MadeUpPicture.Look {
        let small = try #require(PreviewPictures.small(data, width: width))
        return try #require(MadeUpPicture.look(at: small))
    }

    @Test func aLargePictureIsMadeSmall() throws {
        #expect(try small(MadeUpPicture.data(1_800, 1_000)) == Look("public.jpeg", 900, 500))
        #expect(try small(MadeUpPicture.data(1_200, 1_500, type: .jpeg)) == Look("public.jpeg", 900, 1_125))
        #expect(try small(MadeUpPicture.data(600, 300), width: 128) == Look("public.jpeg", 128, 64))
    }

    @Test func aSmallOneKeepsItsSize() throws {
        #expect(try small(MadeUpPicture.data(300, 200)) == Look("public.jpeg", 300, 200))
    }

    @Test func oneWithTransparencyStaysPNG() throws {
        #expect(try small(MadeUpPicture.data(1_800, 900, hasAlpha: true)) == Look("public.png", 900, 450))
    }

    /// It is as wide as it is shown, not as it is saved.
    @Test func aTurnedPhotoIsTurnedBack() throws {
        #expect(
            try small(MadeUpPicture.data(1_000, 1_800, type: .jpeg, orientation: 6)) == Look("public.jpeg", 900, 500))
    }

    @Test func aVeryTallOneIsNotSavedWhole() throws {
        #expect(try small(MadeUpPicture.data(900, 17_000)).height <= 1_800)
    }

    /// A small file can be a huge picture.
    @Test func aHugePictureIsNotRead() {
        let data = MadeUpPicture.data(5_000, 3_201)
        #expect(!data.isEmpty && data.count < 1_000_000 && PreviewPictures.small(data) == nil)
    }

    /// Deep ones take more room for each pixel.
    @Test func aDeepPictureHasFewerPixels() throws {
        let small = MadeUpPicture.deep(1_000, 500, bits: 16, type: .png)
        #expect(MadeUpPicture.depth(of: small) == 16)
        #expect(try self.small(small) == Look("public.jpeg", 900, 450))
        #expect(PreviewPictures.small(MadeUpPicture.deep(4_000, 2_001, bits: 16, type: .png)) == nil)
        let floats = MadeUpPicture.deep(5_656, 5_656, bits: 32, type: .tiff)
        #expect(MadeUpPicture.depth(of: floats) == 32 && PreviewPictures.small(floats) == nil)
    }

    @Test func itCountsTheRoomAPictureTakes() {
        func fits(_ width: Double, _ height: Double, _ depth: Double?, isMoving: Bool = false) -> Bool {
            PreviewPictures.fits(width: width, height: height, depth: depth, isMoving: isMoving)
        }
        #expect(fits(4_000, 4_000, 8) && !fits(4_000, 4_001, 8))
        #expect(fits(4_000, 4_000, 1) && !fits(4_000, 4_001, 1))
        #expect(fits(4_000, 2_000, 16) && !fits(4_000, 2_001, 16) && fits(4_000, 2_000, 10))
        #expect(fits(2_000, 2_000, 8, isMoving: true) && !fits(2_000, 2_001, 8, isMoving: true))
        #expect(!fits(10, 10, 32) && !fits(10, 10, nil) && !fits(10, 10, 0))
    }

    /// Those that pages use say how deep they are. One that doesn't is refused.
    @Test(arguments: [UTType.png, .jpeg, .gif, .ico])
    func theUsualKindsAreRead(_ type: UTType) throws {
        let data = MadeUpPicture.data(64, 64, type: type)
        #expect(try small(data).width == 64)
    }

    /// While one picture is read, those before and after it may be too.
    @Test func aMovingPictureHasFewerPixels() throws {
        #expect(try small(MadeUpPicture.data(2_500, 2_000, type: .gif)).width == 900)
        let moving = MadeUpPicture.data(2_500, 2_000, type: .gif, frames: 2)
        #expect(MadeUpPicture.look(at: moving)?.width == 2_500 && PreviewPictures.small(moving) == nil)
        #expect(try small(MadeUpPicture.data(300, 200, type: .gif, frames: 2)).width == 300)
    }

    /// An icon has its sizes as pictures of one file, which don't move.
    @Test func theLargestSizeOfAnIconIsTaken() throws {
        #expect(try small(MadeUpPicture.data(64, 64, type: .ico, frames: 2)).width == 64)
    }

    /// What such a file says about its size can be wrong by far, whatever it calls itself.
    @Test(arguments: [UTType.heic, UTType("public.avif") ?? .data])
    func aContainerIsNotRead(_ type: UTType) throws {
        let data = MadeUpPicture.data(64, 64, type: type)
        // A Mac without an encoder for one, such as a virtual one, can't make it.
        guard !data.isEmpty else { return }
        for (brand, kind) in [("heic", "public.heic"), ("mif1", "public.heif"), ("avif", "public.avif")] {
            var renamed = data
            // The list of names goes from the 8th byte to the end of the first box, with a number in the second place.
            for start in stride(from: 8, to: Int(data[3]), by: 4) where start != 12 {
                renamed.replaceSubrange(start..<(start + 4), with: Data(brand.utf8))
            }
            #expect(MadeUpPicture.look(at: renamed)?.type == kind)
            #expect(PreviewPictures.small(renamed) == nil, "\(brand)")
            #expect(PreviewPictures.small(MadeUpPicture.icon(holding: renamed)) == nil, "\(brand)")
        }
        // The icon is a sound one otherwise.
        #expect(try small(MadeUpPicture.icon(holding: MadeUpPicture.data(64, 64))).width == 64)
    }

    @Test func webPIsRead() throws {
        // Two by two pixels.
        let data = try #require(
            Data(
                base64Encoded:
                    "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoCAAIAAUAmJaACdLoB+AADsAD+8ut//NgVzXPv9//S4P0uD9Lg/9KQAAA="))
        #expect(try small(data).width == 2)
    }

    @Test func dataThatIsNoPictureIsNil() {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9"><rect width="9" height="9"/></svg>"#
        let pdf = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 50, height: 50)
        if let target = CGDataConsumer(data: pdf), let context = CGContext(consumer: target, mediaBox: &box, nil) {
            context.beginPDFPage(nil)
            context.endPDFPage()
            context.closePDF()
        }
        #expect(pdf.length > 0)
        for data in [
            Data(), Data("<html>".utf8), Data(svg.utf8), pdf as Data, MadeUpPicture.data(90, 90, type: .tiff),
            MadeUpPicture.data(90, 90, type: .bmp), MadeUpPicture.data(90, 90).prefix(40),
        ] {
            #expect(PreviewPictures.small(data) == nil)
        }
    }

    /// Where a photo was taken is nobody's business.
    @Test func nothingButThePictureIsKept() throws {
        let image = try #require(
            CGImageSourceCreateWithData(MadeUpPicture.data(50, 50) as CFData, nil)
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let latitude: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"]
        let place = [kCGImagePropertyGPSDictionary: latitude] as CFDictionary
        CGImageDestinationAddImage(target, image, place)
        #expect(CGImageDestinationFinalize(target))
        func hasPlace(_ data: Data) -> Bool {
            let source = CGImageSourceCreateWithData(data as CFData, nil)
            let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
            return properties?[kCGImagePropertyGPSDictionary] != nil
        }
        #expect(hasPlace(data as Data))
        #expect(!hasPlace(try #require(PreviewPictures.small(data as Data))))
    }
}
