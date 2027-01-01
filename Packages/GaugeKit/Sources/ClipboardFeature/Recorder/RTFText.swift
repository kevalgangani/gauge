import AppKit

/// Takes the text out of RTF.
enum RTFText {
    /// The source and the text it shows; nil when that can't be told for sure.
    static func texts(of data: Data) -> [String]? {
        guard data.starts(with: Data(#"{\rtf"#.utf8)), let source = withoutFonts(data) else { return nil }
        // AppKit reads RTF by itself. HTML it would hand to WebKit, which opens what the page names.
        let options = [NSAttributedString.DocumentReadingOptionKey.documentType: NSAttributedString.DocumentType.rtf]
        guard let text = try? NSAttributedString(data: source, options: options, documentAttributes: nil),
            let markup = String(data: data, encoding: .utf8)
        else { return nil }
        return [markup, text.string]
    }

    /// `data` with its font tables turned into groups AppKit passes over. It looks on the Mac for each font it
    /// knows the name of, and one that isn't there takes milliseconds: a small text can name thousands.
    private static func withoutFonts(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard hasOnlyWesternBytes(data, bytes) else { return nil }
        let table = Data(#"\fonttbl"#.utf8)
        // Of the same length, so nothing else moves.
        let skipped = Data(#"\*\fonts"#.utf8)
        var result = data
        for start in places(of: table, in: data) {
            let end = start + table.count
            // Only as the first word of a group: elsewhere what follows would be passed over as well.
            guard start >= 2, bytes[start - 1] == UInt8(ascii: "{"), bytes[start - 2] != UInt8(ascii: "\\"),
                end < bytes.count, !isLetter(bytes[end])
            else { return nil }
            result.replaceSubrange(start..<end, with: skipped)
        }
        return result
    }

    /// Whether every letter can be told without its font. One above 127 can't, unless all fonts are Western.
    private static func hasOnlyWesternBytes(_ data: Data, _ bytes: [UInt8]) -> Bool {
        let isPlain =
            !bytes.contains { $0 > 127 }
            && !places(of: Data(#"\'"#.utf8), in: data).contains { place in
                // A digit from 0 to 7 comes first in the others.
                place + 2 >= bytes.count || !(UInt8(ascii: "0")...UInt8(ascii: "7")).contains(bytes[place + 2])
            }
        if isPlain { return true }
        func follows(_ word: String, _ allowed: [String]) -> [Bool] {
            places(of: Data(word.utf8), in: data).map { place in
                let value = bytes[(place + word.utf8.count)...].prefix { (0x30...0x39).contains($0) }
                return allowed.contains { value.elementsEqual($0.utf8) }
            }
        }
        let pages = follows(#"\ansicpg"#, ["1252"])
        return !pages.isEmpty && pages.allSatisfy { $0 } && follows(#"\fcharset"#, ["0", "1", "2"]).allSatisfy { $0 }
            && follows(#"\cpg"#, []).isEmpty
    }

    private static func places(of word: Data, in data: Data) -> [Int] {
        var places: [Int] = []
        var start = data.startIndex
        while let range = data.range(of: word, in: start..<data.endIndex) {
            places.append(range.lowerBound - data.startIndex)
            start = range.upperBound
        }
        return places
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        // ASCII letters of either case.
        (0x61...0x7A).contains(byte | 0x20)
    }
}
