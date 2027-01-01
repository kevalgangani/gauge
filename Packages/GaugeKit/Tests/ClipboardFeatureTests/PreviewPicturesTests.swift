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
        _ width: Int, _ height: Int, type: UTType = .png, hasAlpha: Bool = false, orientation: Int = 1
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
        guard let image = context.makeImage(),
            let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { return Data() }
        CGImageDestinationAddImage(target, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : Data()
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
        #expect(try small(MadeUpPicture.data(900, 18_000)).height <= 1_800)
    }

    /// A small file can be a huge picture.
    @Test func aHugePictureIsNotRead() {
        let data = MadeUpPicture.data(8_000, 4_001)
        #expect(!data.isEmpty && data.count < 1_000_000 && PreviewPictures.small(data) == nil)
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
        for data in [Data(), Data("<html>".utf8), Data(svg.utf8), pdf as Data, MadeUpPicture.data(90, 90).prefix(40)] {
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
