import Foundation

/// A picture's file as anyone can have made it, before macOS reads it.
///
/// A PNG can have texts and a color profile in it that are packed, so that a small file keeps macOS busy for many
/// seconds, which nothing can stop. An icon can have such a PNG inside.
enum PictureFile {
    static let pngStart = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    static let iconStart = Data([0, 0, 1, 0])

    /// The parts of a PNG that make the picture, each with the most bytes it can have. The color profile isn't among
    /// them, so a picture made for another color space looks a little different.
    private static let parts: [Data: Int] = [
        Data("IHDR".utf8): 13, Data("PLTE".utf8): 3 * 256, Data("tRNS".utf8): 256, Data("gAMA".utf8): 4,
        Data("cHRM".utf8): 32, Data("sRGB".utf8): 1, pixels: .max, end: 0,
    ]
    private static let pixels = Data("IDAT".utf8)
    private static let end = Data("IEND".utf8)

    /// The most sizes of an icon that are looked at, and how long the list's start and each line of it are.
    private static let mostSizes = 32
    private static let (listStart, listLine) = (6, 16)

    /// `data` with nothing but the picture in it, if it is a PNG or an icon; any other kind as it is. Nil when a
    /// length or a place in it is wrong.
    static func cleaned(_ data: Data) -> Data? {
        if data.starts(with: pngStart) { return cleanedPNG(data) }
        return data.starts(with: iconStart) ? cleanedIcon(data) : data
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
            }
            if name == end { return cleaned }
            rest = rest.dropFirst(12 + length)
        }
        return nil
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
            } else if picture.starts(with: [40, 0, 0, 0]) {
                // How the description of plain pixels begins: with its own length.
                pictures.append((Data(line.prefix(8)), Data(picture)))
            }
        }
        return pictures.isEmpty ? nil : icon(of: pictures)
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
