import CoreGraphics
import Foundation
import ImageIO

/// A picture that was copied, as far as Gauge's own process may look at it.
///
/// Whatever ImageIO is asked about a file, if only for the size, it first unpacks the texts that are in it and puts the
/// notes of programs together: 10 MB can take gigabytes. So in Gauge it is asked about two kinds only, and about any
/// other just for its type.
enum CopiedPicture {
    /// None that macOS knows.
    case nothing
    /// One that ImageIO may be asked about: a JPEG with few notes, or a PNG with nothing in it but the picture.
    case safe(CGImageSource, type: String)
    /// Any other. It is for ``PictureHelper``.
    case foreign

    /// What `data` is decides, and not what it was called when it was copied.
    init(_ data: Data) {
        guard let (source, type) = PictureDecoder.source(data) else {
            self = .nothing
            return
        }
        switch type {
        case "public.jpeg" where Self.hasFewNotes(data): self = .safe(source, type: type)
        case "public.png": self = Self.cleanedPNG(data).map { .safe($0, type: type) } ?? .foreign
        default: self = .foreign
        }
    }

    /// The size that `data` is shown in, as far as Gauge can tell: nil for what is no picture, and when it takes
    /// ``PictureHelper`` to find out, which `isForeign` says.
    static func size(of data: Data) -> (size: CGSize?, isForeign: Bool) {
        let picture = CopiedPicture(data)
        if case .nothing = picture { return (nil, false) }
        var about: PictureDecoder.About?
        if case .safe(let source, _) = picture { about = PictureDecoder.about(source) }
        // A PNG says it at its start, also when the rest of it can't be read.
        guard let size = sizeOfPNG(data) ?? about?.size else { return (nil, true) }
        return (about?.isTurned == true ? CGSize(width: size.height, height: size.width) : size, false)
    }

    // MARK: PNG

    /// A PNG of which only the picture is left, its colors and which side is up. What moves in it is gone too, and
    /// ImageIO takes it for a still one.
    static func cleanedPNG(_ data: Data) -> CGImageSource? {
        guard data.starts(with: PictureFile.pngStart), let cleaned = PictureFile.cleaned(data),
            let (source, type) = PictureDecoder.source(cleaned), type == "public.png"
        else { return nil }
        return source
    }

    /// The size in the first part of a PNG; nil when that isn't there.
    private static func sizeOfPNG(_ data: Data) -> CGSize? {
        // The start of the file, 13 as the length of the part, its name, and two numbers of 4 bytes.
        let start = PictureFile.pngStart + Data([0, 0, 0, 13]) + Data("IHDR".utf8)
        guard data.count >= start.count + 13, data.starts(with: start) else { return nil }
        func number(_ place: Int) -> Int { data.dropFirst(place).prefix(4).reduce(0) { $0 << 8 | Int($1) } }
        let (width, height) = (number(start.count), number(start.count + 4))
        let allowed = 1...Int(Int32.max)
        return allowed.contains(width) && allowed.contains(height) ? CGSize(width: width, height: height) : nil
    }

    // MARK: JPEG

    /// The most bytes of notes in a JPEG that Gauge opens. A camera's fit in 64 KB. Measured on macOS 27.3, asking for
    /// the properties took up to 47 bytes for each, and with a long list of different names 6 s for 1 MB.
    private static let mostNotes = 262_144

    /// What each part of a color profile begins with.
    private static let profile = Data("ICC_PROFILE\0".utf8)

    /// Whether `data` is a JPEG whose parts before the picture itself have few bytes, its color profile left out: that
    /// is at most 17 MB and isn't packed. ImageIO doesn't read those that come later. One that has anything between
    /// its parts isn't to be trusted.
    static func hasFewNotes(_ data: Data) -> Bool {
        var rest = data
        guard rest.starts(with: [0xFF, 0xD8]) else { return false }
        rest = rest.dropFirst(2)
        var notes = 0
        while notes <= mostNotes {
            // 255, what it is, and its length, which counts itself.
            let start = Array(rest.prefix(4))
            guard start.count == 4, start[0] == 0xFF, (0xC0...0xFE).contains(start[1]),
                !(0xD0...0xD9).contains(start[1])
            else { return false }
            let length = Int(start[2]) << 8 | Int(start[3])
            guard length >= 2, rest.count >= 2 + length else { return false }
            // The picture begins.
            if start[1] == 0xDA { return true }
            let isProfile = start[1] == 0xE2 && rest.dropFirst(4).starts(with: Self.profile)
            if !isProfile { notes += 2 + length }
            rest = rest.dropFirst(2 + length)
        }
        return false
    }
}
