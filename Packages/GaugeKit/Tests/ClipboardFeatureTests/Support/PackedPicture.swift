import Foundation
import ImageIO

@testable import ClipboardFeature

/// Small files that take hundreds of megabytes once ImageIO is asked anything about them.
enum PackedPicture: String, CaseIterable, Codable {
    /// Sixty texts of 7 MB each, packed.
    case png
    /// Each of its texts is the same 10 MB.
    case tiff
    /// A list of 280,000 words in what programs wrote down.
    case jpeg
    /// What an iPhone writes for itself, a list whose entries are all the same list, six times over.
    case makerNote

    var data: Data? {
        switch self {
        case .png:
            guard let still = try? PictureHelperTests.picture(50, 50) else { return nil }
            var png = MadeUpPNG(still)
            // Zeros would be an empty text.
            let text = Data("Comment\0\0".utf8) + MadeUpPNG.pack(Data(repeating: 65, count: 7_000_000))
            png.insert(MadeUpPNG.Chunk(name: "zTXt", content: text), count: 60)
            return png.data
        case .tiff: return Self.tiff(text: 10_000_000)
        case .jpeg: return Self.jpeg(words: 280_000)
        case .makerNote: return Self.jpeg(depth: 6)
        }
    }

    private static func bytes(_ number: Int, _ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: number >> (8 * $0)) })
    }

    /// Ten pixels wide and high. Its texts have `text` bytes, which are in the file once.
    private static func tiff(text: Int) -> Data {
        let (pixels, place) = (100, 108)
        // Number, kind, how many, and the value or its place.
        var tags = [
            (256, 4, 1, 10), (257, 4, 1, 10), (258, 3, 1, 8), (259, 3, 1, 1), (262, 3, 1, 1), (273, 4, 1, 8),
            (277, 3, 1, 1), (278, 4, 1, 10), (279, 4, 1, pixels),
        ]
        tags += [269, 270, 271, 272, 285, 305, 306, 315, 316, 33_432].map { ($0, 2, text, place) }
        tags.sort { $0.0 < $1.0 }
        let lines = tags.map { bytes($0.0, 2) + bytes($0.1, 2) + bytes($0.2, 4) + bytes($0.3, 4) }
        return Data("II*\0".utf8) + bytes(place + text, 4) + Data(count: pixels)
            + Data(repeating: 65, count: text - 1) + Data([0]) + bytes(tags.count, 2) + lines.reduce(Data(), +)
            + Data(count: 4)
    }

    /// With more notes than fit in one part, which a file has in many.
    static func jpeg(words: Int) -> Data? {
        guard let plain = try? PictureHelperTests.picture(50, 50, type: "public.jpeg") else { return nil }
        let start = """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\
            <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/"
            """
        let end = "</rdf:Description></rdf:RDF></x:xmpmeta>"
        let list = String(repeating: "<rdf:li>a</rdf:li>", count: words)
        let whole = Data("\(start)><dc:subject><rdf:Bag>\(list)</rdf:Bag></dc:subject>\(end)".utf8)
        let name = "0123456789ABCDEF0123456789ABCDEF"
        let note = "\(start) xmlns:n=\"http://ns.adobe.com/xmp/note/\" n:HasExtendedXMP=\"\(name)\">\(end)"
        func part(_ content: Data) -> Data {
            Data([0xFF, 0xE1]) + Data(bytes(content.count + 2, 2).reversed()) + content
        }
        var notes = part(Data("http://ns.adobe.com/xap/1.0/\0\(note)".utf8))
        for place in stride(from: 0, to: whole.count, by: 65_000) {
            notes += part(
                Data("http://ns.adobe.com/xmp/extension/\0\(name)".utf8) + Data(bytes(whole.count, 4).reversed())
                    + Data(bytes(place, 4).reversed()) + whole[place..<min(place + 65_000, whole.count)])
        }
        return plain.prefix(2) + notes + plain.dropFirst(2)
    }

    /// A JPEG whose notes name one text 10 to the power of `depth` times. With 7 it is 3.5 GB, with 20 it never ends,
    /// so never more than 6 here.
    private static func jpeg(depth: Int) -> Data? {
        guard depth <= 6, let plain = try? PictureHelperTests.picture(50, 50, type: "public.jpeg") else { return nil }
        func number(_ number: Int, _ count: Int) -> Data { Data(bytes(number, count).reversed()) }
        // A text of 64 letters, and lists of ten times what is before them.
        let things =
            [Data([0x5F, 0x10, 64]) + Data(repeating: 65, count: 64)]
            + (0..<depth).map { Data([0xAA]) + Data(repeating: UInt8($0), count: 10) }
        var list = Data("bplist00".utf8)
        var places = Data()
        for thing in things {
            places += number(list.count, 2)
            list += thing
        }
        let end = list.count
        list += places + Data(count: 6) + Data([2, 1]) + number(things.count, 8) + number(things.count - 1, 8)
        list += number(end, 8)
        /// A list of one tag.
        func tag(_ tag: Int, _ kind: Int, _ count: Int, _ value: Int) -> Data {
            number(1, 2) + number(tag, 2) + number(kind, 2) + number(count, 4) + number(value, 4) + number(0, 4)
        }
        let note = Data("Apple iOS\0".utf8) + Data([0, 1]) + Data("MM".utf8) + tag(3, 7, list.count, 32) + list
        let notes = Data("Exif\0\0MM\0*".utf8) + number(8, 4) + tag(0x8769, 4, 1, 26) + tag(0x927C, 7, note.count, 44)
        let part = notes + note
        return plain.prefix(2) + Data([0xFF, 0xE1]) + number(part.count + 2, 2) + part + plain.dropFirst(2)
    }

    /// The most memory this process took until now, in megabytes.
    static var peak: Int {
        var usage = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Int(usage.ri_lifetime_max_phys_footprint / 1_000_000)
    }

    /// What ImageIO takes for its properties, to check that the file does what it is made for.
    static func ask(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }
        _ = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
    }
}
