import CoreGraphics
import Foundation

extension PictureFile {
    /// The size that a PNG is shown in, as its first part says; nil when that isn't there.
    static func size(ofPNG data: Data) -> CGSize? {
        // The start of the file, 13 as the length of the part, its name, and two numbers of 4 bytes.
        let start = pngStart + Data([0, 0, 0, 13]) + Data("IHDR".utf8)
        guard data.count >= start.count + 13, data.starts(with: start) else { return nil }
        func number(_ place: Int) -> Int { data.dropFirst(place).prefix(4).reduce(0) { $0 << 8 | Int($1) } }
        let (width, height) = (number(start.count), number(start.count + 4))
        let allowed = 1...Int(Int32.max)
        guard allowed.contains(width), allowed.contains(height) else { return nil }
        // From 5 on it lies on its side.
        let isTurned = side(ofPNG: data) ?? 1 >= 5
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Which side of a PNG is up, as the first notes of a camera in it say. Nil when it is the usual one.
    private static func side(ofPNG data: Data) -> UInt8? {
        var rest = data.dropFirst(pngStart.count)
        while rest.count >= 12 {
            let length = rest.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            let name = rest.dropFirst(4).prefix(4)
            guard length <= rest.count - 12, !name.elementsEqual("IEND".utf8) else { return nil }
            if name.elementsEqual("eXIf".utf8) { return side(in: rest.dropFirst(8).prefix(length)) }
            rest = rest.dropFirst(12 + length)
        }
        return nil
    }
}
