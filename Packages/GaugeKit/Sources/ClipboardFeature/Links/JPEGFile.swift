import CoreGraphics
import Foundation

/// A JPEG's file as anyone can have made it, followed from part to part before macOS reads it.
///
/// Cameras and programs write notes beside the picture, and ImageIO reads them all, whatever it is asked. Some name a
/// part of themselves again and again: 41 KB can take gigabytes, or never end. So only ``cleaned`` is for ImageIO.
struct JPEGFile {
    static let start = Data([0xFF, 0xD8])

    /// The most parts that are followed, and the most scans: a picture that comes sharper and sharper has some ten.
    /// Each costs time for all pixels, however small it is in the file, and nothing can stop that.
    private static let (mostParts, mostScans) = (10_000, 100)
    /// The most bytes of a color profile. Those of printing have up to about 3 MB. Without it the colors are a little
    /// different.
    private static let mostOfProfile = 3_000_000

    private static let (jfif, profile) = (Data("JFIF\0".utf8), Data("ICC_PROFILE\0".utf8))
    // not a text: how the part begins
    private static let exif = Data("Exif\0\0".utf8)
    // not a text: how the part begins
    private static let adobe = Data("Adobe".utf8)

    private let data: Data
    /// What makes the picture, as it is in the file. All places count from the file's start.
    private var kept: [Range<Int>] = []
    /// What Gauge writes anew.
    private var (jfifPart, adobePart): (Data?, Data?)
    private var profileParts: [Range<Int>] = []
    private var scans = 0
    /// Whether all was followed to the end of the first picture.
    private var isWhole = false
    private var hasNotes = false
    /// Which side is up; nil when it is the usual one, or that can't be read.
    private var side: UInt8?
    /// Before it is turned.
    private var pixels: CGSize?

    /// The size it is shown in, as its frame says; nil when there is none.
    var size: CGSize? {
        // From 5 on it lies on its side.
        pixels.map { side ?? 1 >= 5 ? CGSize(width: $0.height, height: $0.width) : $0 }
    }

    /// Nil when `data` doesn't begin as a JPEG. With `onlySize` it is followed no further than to the picture itself.
    init?(_ data: Data, onlySize: Bool = false) {
        guard data.starts(with: Self.start) else { return nil }
        self.data = data
        data.withUnsafeBytes { follow($0, onlySize: onlySize) }
    }

    // MARK: Following

    private mutating func follow(_ bytes: UnsafeRawBufferPointer, onlySize: Bool) {
        var place = Self.start.count
        for _ in 0..<Self.mostParts {
            // Each part begins with 255, which can be there several times, and what it is.
            guard place < bytes.count, bytes[place] == 0xFF else { return }
            while place + 1 < bytes.count, bytes[place + 1] == 0xFF { place += 1 }
            guard place + 1 < bytes.count else { return }
            let kind = bytes[place + 1]
            if kind == 0xD9 {
                isWhole = pixels != nil && scans > 0
                return
            }
            // Then comes its length, which counts itself.
            guard place + 4 <= bytes.count else { return }
            let end = place + 2 + (Int(bytes[place + 2]) << 8 | Int(bytes[place + 3]))
            guard end >= place + 4, end <= bytes.count else { return }
            if kind == 0xDA {
                guard !onlySize, pixels != nil, scans < Self.mostScans else { return }
                scans += 1
                let next = Self.endOfScan(from: end, in: bytes)
                keep(place..<next)
                place = next
            } else {
                guard take(kind, place..<end, in: bytes) else { return }
                place = end
            }
        }
    }

    /// The place of the next part after the packed pixels that begin at `place`. In them 255 comes only before a zero
    /// or one of eight marks to start again from.
    private static func endOfScan(from place: Int, in bytes: UnsafeRawBufferPointer) -> Int {
        var place = place
        while place < bytes.count, let base = bytes.baseAddress,
            let found = memchr(base + place, 0xFF, bytes.count - place)
        {
            place = base.distance(to: UnsafeRawPointer(found))
            guard place + 1 < bytes.count else { break }
            switch bytes[place + 1] {
            case 0, 0xD0...0xD7: place += 2
            case 0xFF: place += 1
            default: return place
            }
        }
        return bytes.count
    }

    private mutating func keep(_ range: Range<Int>) {
        if let last = kept.last, last.upperBound == range.lowerBound {
            kept[kept.count - 1] = last.lowerBound..<range.upperBound
        } else {
            kept.append(range)
        }
    }

    /// Keeps the part in `range` if it makes the picture. False when it is none that can be followed.
    private mutating func take(_ kind: UInt8, _ range: Range<Int>, in bytes: UnsafeRawBufferPointer) -> Bool {
        switch kind {
        case 0xC4, 0xCC, 0xDB, 0xDD:
            // How it is packed, how exact it is, and how often to start again.
            keep(range)
        case 0xC0...0xCF where kind != 0xC8:
            return takeFrame(range, in: bytes)
        case 0xE0...0xEF, 0xFE:
            // Notes. Those after the picture began say nothing about it.
            if scans == 0 { read(kind, range) }
        default:
            return false
        }
        return true
    }

    /// The frame has the size: how many bits, the height, the width, and the colors.
    private mutating func takeFrame(_ range: Range<Int>, in bytes: UnsafeRawBufferPointer) -> Bool {
        guard pixels == nil, range.count >= 10 else { return false }
        func number(_ place: Int) -> Int { Int(bytes[place]) << 8 | Int(bytes[place + 1]) }
        let (height, width) = (number(range.lowerBound + 5), number(range.lowerBound + 7))
        guard height > 0, width > 0 else { return false }
        pixels = CGSize(width: width, height: height)
        keep(range)
        return true
    }

    private mutating func read(_ kind: UInt8, _ range: Range<Int>) {
        let content = bytes(in: range.lowerBound + 4..<range.upperBound)
        if kind == 0xE0, content.count >= 14, content.starts(with: Self.jfif), jfifPart == nil {
            // The version and how many pixels an inch has. After them comes how large its small picture is: none.
            jfifPart = content.prefix(12) + Data([0, 0])
        } else if kind == 0xE1, content.starts(with: Self.exif), !hasNotes {
            hasNotes = true
            side = PictureFile.side(in: content.dropFirst(Self.exif.count))
        } else if kind == 0xE2, content.starts(with: Self.profile), profileParts.count <= 255 {
            profileParts.append(range.lowerBound + 4 + Self.profile.count..<range.upperBound)
        } else if kind == 0xEE, content.count >= 12, content.starts(with: Self.adobe) {
            // How the colors are meant. As with the program that everyone reads JPEGs with, the last one counts.
            adobePart = Data(content.prefix(12))
        }
    }

    private func bytes(in range: Range<Int>) -> Data {
        data[data.startIndex + range.lowerBound..<data.startIndex + range.upperBound]
    }

    // MARK: Cleaning

    /// The same picture with nothing else in the file but its colors and which side is up, put together anew. Nil when
    /// it couldn't be followed to its end.
    var cleaned: Data? {
        guard isWhole else { return nil }
        let profile = wholeProfile
        var cleaned = Data()
        cleaned.reserveCapacity(1_000 + (kept + profile).reduce(0) { $0 + $1.count + 20 })
        cleaned += Self.start
        if let jfifPart { cleaned += Self.part(0xE0, jfifPart) }
        if let side { cleaned += Self.part(0xE1, Self.exif + PictureFile.notes(turning: side)) }
        if let adobePart { cleaned += Self.part(0xEE, adobePart) }
        for range in profile { cleaned += Self.part(0xE2, Self.profile + bytes(in: range)) }
        for range in kept { cleaned += bytes(in: range) }
        return cleaned + [0xFF, 0xD9]
    }

    /// The parts of the color profile: each begins with its number and how many there are. Empty unless all are there,
    /// one after the other.
    private var wholeProfile: [Range<Int>] {
        guard let count = UInt8(exactly: profileParts.count), count > 0,
            profileParts.reduce(0, { $0 + $1.count }) <= Self.mostOfProfile,
            zip(1...count, profileParts).allSatisfy({ bytes(in: $1).prefix(2).elementsEqual([$0, count]) })
        else { return [] }
        return profileParts
    }

    private static func part(_ kind: UInt8, _ content: Data) -> Data {
        let length = content.count + 2
        return Data([0xFF, kind, UInt8(length >> 8), UInt8(length & 255)]) + content
    }
}
