import Foundation

/// A picture's file as anyone can have made it, before macOS reads it.
///
/// A PNG can have texts and a color profile in it that are packed, so that a small file keeps macOS busy for many
/// seconds, which nothing can stop. An icon can have such a PNG inside. For a JPEG see ``JPEGFile``.
enum PictureFile {
    static let pngStart = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    static let iconStart = Data([0, 0, 1, 0])

    /// The parts of a PNG that make the picture, each with the most bytes it can have.
    private static let parts: [Data: Int] = [
        Data("IHDR".utf8): 13, Data("PLTE".utf8): 3 * 256, Data("tRNS".utf8): 256, Data("gAMA".utf8): 4,
        Data("cHRM".utf8): 32, Data("sRGB".utf8): 1, pixels: .max, end: 0,
    ]
    /// The color profile, without which a picture made for another color space has other colors. It is packed, so only
    /// one is kept, and a longer one is left out. Measured on macOS 27.3 with up to 64 KB, which can be 62 MB
    /// unpacked: it takes at most 0.03 s and 50 MB more than without it.
    private static let profile = Data("iCCP".utf8)
    private static let mostOfProfile = 65_536
    /// What the camera wrote down.
    private static let notes = Data("eXIf".utf8)
    private static let pixels = Data("IDAT".utf8)
    private static let end = Data("IEND".utf8)

    /// The most sizes of an icon that are looked at, and how long the list's start and each line of it are.
    private static let mostSizes = 32
    private static let (listStart, listLine) = (6, 16)

    /// `data` with nothing but the picture in it, put together anew. Nil when it is no PNG, icon or JPEG, or when a
    /// length or a place in it is wrong: it isn't for Gauge's own process then.
    static func cleaned(_ data: Data) -> Data? {
        if data.starts(with: pngStart) { return cleanedPNG(data) }
        return data.starts(with: iconStart) ? cleanedIcon(data) : JPEGFile(data)?.cleaned
    }

    private static func cleanedPNG(_ data: Data) -> Data? {
        var cleaned = pngStart
        var seen: Set<Data> = []
        var rest = data.dropFirst(pngStart.count)
        // Each part has its length, its name, as many bytes as it says, and a checksum.
        while rest.count >= 12 {
            let length = Int(number(in: rest.prefix(4).reversed()))
            guard length <= rest.count - 12 else { return nil }
            let name = Data(rest.dropFirst(4).prefix(4))
            if let most = parts[name], name == pixels || seen.insert(name).inserted {
                guard length <= most else { return nil }
                cleaned.append(rest.prefix(12 + length))
            } else if name == profile, length <= mostOfProfile, seen.insert(name).inserted {
                cleaned.append(rest.prefix(12 + length))
            } else if name == notes, seen.insert(name).inserted {
                cleaned.append(side(in: rest.dropFirst(8).prefix(length)).map(part(turning:)) ?? Data())
            }
            if name == end { return cleaned }
            rest = rest.dropFirst(12 + length)
        }
        return nil
    }

    /// Which side is up, as the `notes` of a camera say; nil when it is the usual one, or they make no sense.
    static func side(in notes: Data) -> UInt8? {
        let isLittle = notes.starts(with: Data("II*\0".utf8))
        guard isLittle || notes.starts(with: Data("MM\0*".utf8)) else { return nil }
        func read(_ bytes: Data) -> Int { Int(isLittle ? number(in: bytes) : number(in: bytes.reversed())) }
        var rest = notes.dropFirst(read(notes.dropFirst(4).prefix(4)))
        let count = read(rest.prefix(2))
        rest = rest.dropFirst(2)
        for _ in 0..<count where rest.count >= 12 {
            // Its number, its kind, how many there are, and the first.
            if read(rest.prefix(2)) == 0x112 {
                let side = read(rest.dropFirst(8).prefix(2))
                return read(rest.dropFirst(2).prefix(2)) == 3 && (2...8).contains(side) ? UInt8(side) : nil
            }
            rest = rest.dropFirst(12)
        }
        return nil
    }

    /// Notes as a camera's that say only which `side` is up.
    static func notes(turning side: UInt8) -> Data {
        Data("MM\0*".utf8) + [0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, side, 0, 0, 0, 0, 0, 0]
    }

    /// A PNG's part with them.
    private static func part(turning side: UInt8) -> Data {
        let content = notes(turning: side)
        let part = notes + content
        // The checksum of a PNG's part, a CRC-32.
        let sum = ~part.reduce(~UInt32(0)) { sum, byte in
            (0..<8).reduce(sum ^ UInt32(byte)) { sum, _ in sum >> 1 ^ (sum & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        func bytes(_ number: UInt32) -> Data { withUnsafeBytes(of: number.bigEndian) { Data($0) } }
        return bytes(UInt32(content.count)) + part + bytes(sum)
    }

    /// An icon is a list of sizes, each with the place of its picture in the file: a PNG, or plain pixels.
    private static func cleanedIcon(_ data: Data) -> Data? {
        guard data.count >= listStart else { return nil }
        let count = Int(number(in: data.dropFirst(4).prefix(2)))
        guard count > 0, data.count >= listStart + count * listLine else { return nil }
        var pictures: [(line: Data, picture: Data)] = []
        // Together they can't be longer than the file, unless they are the same bytes again and again.
        var left = data.count
        for index in 0..<min(count, mostSizes) {
            let line = data.dropFirst(listStart + index * listLine).prefix(listLine)
            let length = Int(number(in: line.dropFirst(8).prefix(4)))
            let place = Int(number(in: line.dropFirst(12)))
            guard place >= listStart + count * listLine, length <= left, place <= data.count - length else {
                return nil
            }
            left -= length
            let picture = data.dropFirst(place).prefix(length)
            if picture.starts(with: pngStart) {
                guard let cleaned = cleanedPNG(picture) else { return nil }
                pictures.append((Data(line.prefix(8)), cleaned))
            } else if isPlain(picture) {
                pictures.append((Data(line.prefix(8)), Data(picture)))
            }
        }
        return pictures.isEmpty ? nil : icon(of: pictures)
    }

    /// Whether `picture` is plain pixels. They come after a description, which begins with its own length. It can also
    /// say that a whole PNG or JPEG follows, or pixels that are packed.
    private static func isPlain(_ picture: Data) -> Bool {
        [40, 108, 124].contains(number(in: picture.prefix(4))) && picture.count >= 40
            && [0, 3].contains(number(in: picture.dropFirst(16).prefix(4)))
    }

    private static func icon(of pictures: [(line: Data, picture: Data)]) -> Data {
        var icon = iconStart + Data([UInt8(pictures.count), 0])
        var place = listStart + pictures.count * listLine
        for (line, picture) in pictures {
            icon.append(line)
            for number in [UInt32(picture.count), UInt32(place)] {
                withUnsafeBytes(of: number.littleEndian) { icon.append(contentsOf: $0) }
            }
            place += picture.count
        }
        for (_, picture) in pictures { icon.append(picture) }
        return icon
    }

    /// The number that up to four `bytes` make, the lowest first.
    private static func number(in bytes: some Collection<UInt8>) -> UInt32 {
        bytes.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}
