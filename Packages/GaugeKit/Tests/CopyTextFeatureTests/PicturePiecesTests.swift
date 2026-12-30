import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import CopyTextFeature

/// Pins how a large picture is cut up for reading: small enough, whole, in reading order, and never through
/// a line of text.
@Suite struct PicturePiecesTests {
    /// Black bars on white, as lines of text are: `bars` from the top left corner.
    private func picture(_ width: Int, _ height: Int, bars: [CGRect]) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: 0, alpha: 1)
        for bar in bars {
            // Letters, not a line: something changes along it too.
            for x in stride(from: bar.minX, to: bar.maxX, by: 8) {
                context.fill(CGRect(x: x, y: CGFloat(height) - bar.maxY, width: 4, height: bar.height))
            }
        }
        return try #require(context.makeImage())
    }

    /// Lines of text 12 high, 22 apart.
    private func lines(x: CGFloat, width: CGFloat, height: Int) -> [CGRect] {
        stride(from: 10, to: height - 20, by: 22).map { CGRect(x: x, y: CGFloat($0), width: width, height: 12) }
    }

    @Test func aSmallPictureStaysWhole() throws {
        let image = try picture(1600, 900, bars: lines(x: 20, width: 1500, height: 900))
        #expect(PicturePieces.pieces(of: image) == [CGRect(x: 0, y: 0, width: 1600, height: 900)])
    }

    @Test func aTallPictureIsCutBetweenTwoLines() throws {
        let bars = lines(x: 20, width: 700, height: 2400)
        let pieces = PicturePieces.pieces(of: try picture(800, 2400, bars: bars))
        #expect(pieces.count >= 3)
        #expect(pieces.allSatisfy { $0.height <= 900 && $0.width == 800 })
        for bar in bars { #expect(pieces.filter { $0.contains(bar) }.count == 1) }
        // From the top down, with nothing left out.
        #expect(pieces.first?.minY == 0 && pieces.last?.maxY == 2400)
        #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.maxY == $1.minY })
    }

    /// A column is read to its end before the next one.
    @Test func columnsAreCutApartFirst() throws {
        let left = lines(x: 40, width: 1100, height: 1800)
        let right = lines(x: 1300, width: 1100, height: 1800)
        let pieces = PicturePieces.pieces(of: try picture(2500, 1800, bars: left + right))
        let isLeft = pieces.map { $0.maxX < 1300 }
        #expect(isLeft == isLeft.sorted { $0 && !$1 })
        #expect(isLeft.contains(true) && isLeft.contains(false))
        for bar in left + right { #expect(pieces.filter { $0.contains(bar) }.count == 1) }
    }

    /// The frame of a window goes across the blank strip beside its text.
    @Test func aBorderDoesNotKeepColumnsTogether() throws {
        let left = lines(x: 40, width: 1100, height: 800)
        let right = lines(x: 1300, width: 1100, height: 800)
        let image = try picture(2500, 800, bars: left + right)
        let context = try #require(
            CGContext(
                data: nil, width: 2500, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 2500, height: 800))
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 795, width: 2500, height: 1))
        #expect(PicturePieces.pieces(of: try #require(context.makeImage())).count == 2)
    }

    /// Lines across a whole display are cut too, each between two of its words. Together the parts show every
    /// letter once.
    @Test func longLinesAreCutBetweenWords() throws {
        // Words 40 wide, 12 apart, beginning somewhere else in each line; letters are 4 apart.
        let rows = Array(stride(from: 10, to: 800, by: 22))
        let bars = rows.enumerated().flatMap { index, y in
            stride(from: 20 + index % 7 * 9, to: 2900, by: 52).map { CGRect(x: $0, y: y, width: 40, height: 12) }
        }
        let image = try picture(3000, 820, bars: bars)
        #expect(PicturePieces.pieces(of: image) == [CGRect(x: 0, y: 0, width: 3000, height: 820)])
        let parts = PicturePieces.parts(of: image, CGRect(x: 0, y: 0, width: 3000, height: 820))
        #expect(parts.count == 3)
        #expect(parts.allSatisfy { $0.rect.width <= 1600 && $0.rect.height == 820 })
        var ink = 0
        for part in parts {
            #expect(part.image.width == Int(part.rect.width))
            // A word that was cut has fewer than its five letters.
            for run in try words(in: part.image, rows: rows.map { $0 + 6 }) { #expect(run == 5) }
            ink += try dark(part.image)
        }
        #expect(try ink == dark(image))
    }

    @Test func aPieceOfTheRightWidthIsItsOnlyPart() throws {
        let image = try picture(900, 300, bars: lines(x: 10, width: 800, height: 300))
        let parts = PicturePieces.parts(of: image, CGRect(x: 0, y: 20, width: 900, height: 200))
        #expect(parts.map(\.rect) == [CGRect(x: 0, y: 20, width: 900, height: 200)])
        #expect(parts.first?.image.height == 200)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var values = [UInt8](repeating: 0, count: image.width * image.height)
        try values.withUnsafeMutableBytes { buffer in
            let context = try #require(
                CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return values
    }

    private func dark(_ image: CGImage) throws -> Int { try pixels(image).count { $0 < 128 } }

    /// How many letters each word has in `rows`.
    private func words(in image: CGImage, rows: [Int]) throws -> [Int] {
        let values = try pixels(image)
        return rows.flatMap { row in
            let line = values[row * image.width..<(row + 1) * image.width].map { $0 < 128 }
            var (counts, gap, isLetter) = ([Int](), 100, false)
            for isDark in line {
                if isDark, !isLetter {
                    if gap > 8 { counts.append(1) } else { counts[counts.count - 1] += 1 }
                }
                gap = isDark ? 0 : gap + 1
                isLetter = isDark
            }
            return counts
        }
    }

    /// Without any blank strip, as on a photo, every part of it is still read once.
    @Test func aPictureWithoutBlankStripsIsCutAnyway() throws {
        let bars = stride(from: 0, to: 2000, by: 2).map { CGRect(x: 0, y: CGFloat($0), width: 2000, height: 1) }
        let pieces = PicturePieces.pieces(of: try picture(2000, 2000, bars: bars))
        #expect(pieces.allSatisfy { $0.height <= 900 })
        #expect(pieces.map { $0.width * $0.height }.reduce(0, +) == 4_000_000)
    }

    /// Nothing is left out or read twice, whatever the size.
    @Test(arguments: [(1601, 40), (1700, 901), (3333, 2777), (1000, 5001), (5120, 300)])
    func thePiecesAreTheWholePicture(width: Int, height: Int) throws {
        let bars = lines(x: 7, width: CGFloat(width / 2 - 60), height: height)
        let pieces = PicturePieces.pieces(of: try picture(width, height, bars: bars))
        #expect(pieces.map { $0.width * $0.height }.reduce(0, +) == CGFloat(width * height))
        for (index, piece) in pieces.enumerated() {
            #expect(!piece.isEmpty)
            #expect(!pieces.dropFirst(index + 1).contains { $0.insetBy(dx: 0.5, dy: 0.5).intersects(piece) })
        }
    }

    @Test func whereALineIsCountsForTheWholePicture() {
        let piece = CGRect(x: 100, y: 0, width: 100, height: 50)
        let frame = PicturePieces.frame(
            CGRect(x: 0.5, y: 0, width: 0.5, height: 0.2), in: piece, of: CGSize(width: 200, height: 100))
        // Pieces count from the top, frames from the bottom.
        #expect(abs(frame.minX - 0.75) < 0.001 && abs(frame.minY - 0.5) < 0.001)
        #expect(abs(frame.width - 0.25) < 0.001 && abs(frame.height - 0.1) < 0.001)
    }

    @Test func aPieceIsEnlarged() throws {
        let larger = try #require(PicturePieces.enlarged(try picture(150, 40, bars: [])))
        #expect(larger.width == 300 && larger.height == 80)
    }
}
