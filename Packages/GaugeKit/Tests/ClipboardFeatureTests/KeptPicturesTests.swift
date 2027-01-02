import CoreGraphics
import Testing

@testable import ClipboardFeature

/// Pins how many small pictures are kept, and that the ones used last stay.
@Suite struct KeptPicturesTests {
    private func key(_ id: Int64) -> PictureKey {
        PictureKey(
            name: .init(id: id, file: nil), size: PictureSize(room: CGSize(width: 10, height: 10), fills: false))
    }

    private func picture(_ side: Int) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        return try #require(context.makeImage())
    }

    @Test func theyTakeOnlySoManyBytes() throws {
        var kept = KeptPictures(most: 60, mostBytes: 30_000)
        for id in 1...3 { kept.keep(try picture(100), as: key(Int64(id))) }
        // Used again, so the second is the oldest.
        #expect(kept.picture(key(1)) != nil)
        kept.keep(try picture(100), as: key(4))
        #expect(kept.count == 3 && kept.picture(key(2)) == nil)
        // The same once more takes nothing.
        kept.keep(try picture(100), as: key(4))
        #expect(kept.count == 3)
        kept.keep(try picture(173), as: key(5))
        #expect(kept.count == 1 && kept.picture(key(5)) != nil)
        kept.drop { $0.name.id == 5 }
        #expect(kept.count == 0)
        for id in 1...3 { kept.keep(try picture(100), as: key(Int64(id))) }
        #expect(kept.count == 3)
        kept.keep(try picture(200), as: key(6))
        #expect(kept.count == 0)
    }
}
