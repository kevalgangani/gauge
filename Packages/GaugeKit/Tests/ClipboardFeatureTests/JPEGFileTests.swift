import CoreGraphics
import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what is left of a JPEG before macOS reads it, and that it looks as it did.
@Suite struct JPEGFileTests {
    private static let adobe = Data("Adobe".utf8) + Data([0, 100, 0, 0, 0, 0, 1])

    private func plain() throws -> Data { try #require(MadeUpJPEG.data(CGColorSpace.sRGB as String)) }

    private func cleaned(_ data: Data) -> Data? { PictureFile.cleaned(data) }

    /// Notes as a camera's, with which side is up.
    private func notes(_ side: UInt8) -> Data { Data("Exif\0\0".utf8) + PictureFile.notes(turning: side) }

    // MARK: How it looks

    private func looksTheSame(_ data: Data?) throws -> Bool {
        let data = try #require(data)
        let cleaned = try #require(PictureFile.cleaned(data))
        return try #require(MadeUpJPEG.drawn(cleaned)) == #require(MadeUpJPEG.drawn(data))
    }

    @Test(arguments: 1...8) func itIsTurnedAsBefore(_ side: Int) throws {
        let data = try #require(MadeUpJPEG.data(CGColorSpace.sRGB as String, side: side))
        #expect(try looksTheSame(data))
        let size = side >= 5 ? CGSize(width: 30, height: 40) : CGSize(width: 40, height: 30)
        #expect(JPEGFile(data)?.size == size && JPEGFile(data, onlySize: true)?.size == size)
        #expect(MadeUpPicture.look(at: try #require(cleaned(data))) != nil)
        #expect(try JPEGFile(#require(cleaned(data)))?.size == size)
    }

    private static let spaces =
        [CGColorSpace.sRGB, CGColorSpace.displayP3, CGColorSpace.genericGrayGamma2_2, CGColorSpace.genericCMYK]
        .map { $0 as String }

    @Test(arguments: spaces) func itsColorsStay(_ space: String) throws {
        for isProgressive in [false, true] {
            let data = try #require(MadeUpJPEG.data(space, isProgressive: isProgressive))
            #expect(MadeUpJPEG.parts(data).contains { $0.kind == (isProgressive ? 0xC2 : 0xC0) })
            #expect(try looksTheSame(data), "\(space) \(isProgressive)")
        }
    }

    /// For printing there are two ways to pack the colors, and only Adobe's part says which it is.
    @Test func adobesPartSaysWhatTheColorsAre() throws {
        let data = try #require(MadeUpJPEG.data(CGColorSpace.genericCMYK as String))
        let place = try #require(data.range(of: Data("Adobe\0".utf8))).lowerBound + 11
        var other = data
        other[place] = other[place] == 0 ? 2 : 0
        #expect(try looksTheSame(other))
        #expect(MadeUpJPEG.drawn(other) != MadeUpJPEG.drawn(data))
    }

    /// Without the marks in them, its pixels would be others.
    @Test func itsMarksToStartAgainStay() throws {
        let data = MadeUpJPEG.squares()
        #expect(try looksTheSame(data) && cleaned(data) == data)
        let pixels = try #require(MadeUpJPEG.drawn(data)).dropFirst()
        // The middle of the first square, and of the second.
        #expect(Int(pixels[1 + 4 * 4]) > Int(pixels[1 + 12 * 4]) + 20)
    }

    // MARK: What is left

    @Test func onlyWhatMakesThePictureStays() throws {
        let plain = try plain()
        // JFIF's own small picture, of one pixel.
        var extra = MadeUpJPEG.part(0xE0, Data("JFIF\0".utf8) + Data([1, 2, 1, 0, 72, 0, 72, 1, 1, 9, 9, 9]))
        extra += MadeUpJPEG.part(0xE1, notes(6) + Data("Secret".utf8))
        extra += MadeUpJPEG.part(0xE1, notes(3))
        extra += MadeUpJPEG.part(0xEE, Self.adobe + Data("Secret".utf8))
        for kind in Array(UInt8(0xE0)...0xEF) + [0xFE] { extra += MadeUpJPEG.part(kind, Data("Secret".utf8)) }
        let picture = MadeUpJPEG.parts(plain).filter { !(0xE0...0xEF).contains($0.kind) }
        let data = MadeUpJPEG.with(extra, in: plain) + Data("Secret".utf8) + plain
        let cleaned = try #require(cleaned(data))
        #expect(cleaned.range(of: Data("Secret".utf8)) == nil && cleaned.suffix(2) == Data([0xFF, 0xD9]))
        #expect(cleaned.count < plain.count + 100)
        let parts = MadeUpJPEG.parts(cleaned).filter { $0.kind != 0xE2 }
        let expected: [MadeUpJPEG.Part] = [
            .init(kind: 0xE0, content: Data("JFIF\0".utf8) + Data([1, 2, 1, 0, 72, 0, 72, 0, 0])),
            .init(kind: 0xE1, content: notes(6)), .init(kind: 0xEE, content: Self.adobe),
        ]
        #expect(parts == expected + picture)
        // Nothing of it is changed a second time.
        #expect(PictureFile.cleaned(cleaned) == cleaned)
        // The same in the middle of other data.
        #expect(PictureFile.cleaned((Data([1, 2, 3]) + data).dropFirst(3)) == cleaned)
    }

    @Test func notesThatMakeNoSenseTurnNothing() throws {
        let plain = MadeUpJPEG.squares()
        for wrong in [notes(0), notes(9), notes(6).prefix(20), notes(6).prefix(6), notes(1)] {
            #expect(cleaned(MadeUpJPEG.with(MadeUpJPEG.part(0xE1, wrong), in: plain)) == plain)
        }
    }

    @Test func onlyAWholeProfileStays() {
        let plain = MadeUpJPEG.squares()
        func look(_ parts: [(Int, Int)], bytes: Int = 1_000) -> Bool? {
            let profile = parts.reduce(Data()) { all, part in
                all
                    + MadeUpJPEG.part(
                        0xE2,
                        Data("ICC_PROFILE\0".utf8)
                            + [UInt8(truncatingIfNeeded: part.0), UInt8(truncatingIfNeeded: part.1)]
                            + Data(count: bytes))
            }
            return cleaned(MadeUpJPEG.with(profile, in: plain)).map { $0.count > plain.count + bytes }
        }
        #expect(look([(1, 1)]) == true && look([(1, 3), (2, 3), (3, 3)]) == true)
        for wrong in [[(0, 0)], [(1, 2)], [(2, 2)], [(2, 2), (1, 2)], [(1, 2), (1, 2)], [(1, 1), (1, 1)]] {
            #expect(look(wrong) == false, "\(wrong)")
        }
        #expect(look((1...255).map { ($0, 255) }) == true)
        for count in [256, 257, 300] { #expect(look((1...count).map { ($0, count) }) == false) }
        // Nearly three megabytes, as for printing, and more than that.
        #expect(look((1...46).map { ($0, 46) }, bytes: 65_000) == true)
        #expect(look((1...47).map { ($0, 47) }, bytes: 65_000) == false)
    }

    // MARK: What can't be followed

    @Test func whatCantBeFollowedIsntCleaned() throws {
        let plain = MadeUpJPEG.squares()
        #expect(cleaned(plain) != nil)
        // Something between two parts, lengths that are none or too long, and parts that don't belong there.
        let frame = MadeUpJPEG.part(0xC0, Data([8, 0, 8, 0, 8, 1, 1, 0x11, 0]))
        for wrong in [
            Data([0]), Data([0xFF, 0xE1, 0, 0]), Data([0xFF, 0xE1, 0, 1]), Data([0xFF, 0xE1, 0xFF, 0xFF]),
            Data([0xFF, 0xD8]), Data([0xFF, 0xD0]), Data([0xFF, 0]), MadeUpJPEG.part(0xDC, Data([0, 8])), frame,
            MadeUpJPEG.part(0xC8, Data([8])), MadeUpJPEG.part(0xDA, Data([1, 1, 0, 0, 63, 0])), Data([0xFF, 0xD9]),
        ] {
            #expect(cleaned(MadeUpJPEG.with(wrong, in: plain)) == nil, "\(wrong as NSData)")
        }
        for count in 0..<plain.count { #expect(cleaned(plain.prefix(count)) == nil) }
        // More of 255 between two parts are allowed.
        #expect(cleaned(MadeUpJPEG.with(Data([0xFF, 0xFF]), in: plain)) == plain)
        // No height.
        var flat = plain
        let place = try #require(plain.range(of: Data([0xFF, 0xC0]))).lowerBound
        flat[place + 6] = 0
        #expect(cleaned(flat) == nil && JPEGFile(flat)?.size == nil)
    }

    /// Each time all pixels are gone through again, which nothing can stop.
    @Test func manyScansArentForGauge() {
        #expect(cleaned(MadeUpJPEG.squares(scans: 100)) != nil)
        #expect(cleaned(MadeUpJPEG.squares(scans: 101)) == nil)
    }

    /// Millions of them fit in a file.
    @Test func manyPartsTakeNoTime() {
        let plain = MadeUpJPEG.squares()
        let note = MadeUpJPEG.part(0xFE, Data())
        func with(_ count: Int) -> Data {
            MadeUpJPEG.with(Data(repeatElement(note, count: count).joined()), in: plain)
        }
        #expect(cleaned(with(9_000)) == plain)
        let many = with(1_000_000)
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #expect(cleaned(many) == nil)
        #expect(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 200_000_000)
    }

    @Test func itsSizeNeedsNoPicture() throws {
        let data = MadeUpJPEG.with(MadeUpJPEG.part(0xE1, notes(6)), in: MadeUpJPEG.squares())
        let start = try #require(data.range(of: Data([0xFF, 0xDA]))).lowerBound
        #expect(JPEGFile(data.prefix(start), onlySize: true)?.size == CGSize(width: 8, height: 128))
        #expect(JPEGFile(data.prefix(40), onlySize: true)?.size == nil)
        #expect(JPEGFile(Data([0xFF])) == nil)
    }
}
