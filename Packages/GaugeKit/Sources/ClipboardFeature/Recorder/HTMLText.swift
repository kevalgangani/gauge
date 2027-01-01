import Foundation

/// Takes the text out of HTML: no tags, comments, styles or scripts.
///
/// It goes through the bytes once, and gives up on what it isn't sure to read as a browser does.
struct HTMLText {
    /// Tags within a word. Any other starts a new one.
    private static let inline: Set<String> = [
        "a", "abbr", "b", "bdi", "bdo", "big", "cite", "code", "del", "dfn", "em", "font", "i", "ins", "kbd", "mark",
        "q", "s", "samp", "small", "span", "strike", "strong", "sub", "sup", "tt", "u", "var", "wbr",
    ]
    /// Elements whose content isn't shown.
    private static let hidden: Set<String> = ["script", "style"]
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "shy": "\u{AD}",
        "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "laquo": "«", "raquo": "»", "bull": "\u{2022}", "middot": "·",
        "copy": "©", "reg": "®", "trade": "™", "euro": "€", "deg": "°", "szlig": "ß", "zwj": "\u{200D}",
        "zwnj": "\u{200C}",
        // not a text: letters of Danish and Norwegian
        "aelig": "æ", "AElig": "Æ", "oslash": "ø", "Oslash": "Ø",
    ]
    /// The ends of names such as `eacute`, with the mark that goes on the letter.
    private static let accents = [
        "acute": "\u{301}", "grave": "\u{300}", "circ": "\u{302}", "uml": "\u{308}", "tilde": "\u{303}",
        "cedil": "\u{327}", "ring": "\u{30A}", "caron": "\u{30C}",
    ]

    private let bytes: [UInt8]
    private var index = 0
    private var text: [UInt8] = []

    /// The text `data` shows; nil when that can't be told for sure.
    static func text(of data: Data) -> String? {
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let source = String(data: data, encoding: isWide ? .utf16 : .utf8) else { return nil }
        var html = HTMLText(source)
        // A zero or an escape means another encoding than it seems.
        guard !html.bytes.contains(where: { $0 == 0 || $0 == 0x1B }), html.read() else { return nil }
        return String(bytes: html.text, encoding: .utf8)
    }

    private init(_ source: String) {
        var bytes = Array(source.utf8)
        while bytes.last == 0 { bytes.removeLast() }
        self.bytes = bytes
    }

    /// Whether all of it could be read.
    private mutating func read() -> Bool {
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "<"): guard readTag() else { return false }
            case UInt8(ascii: "&"): guard readReference() else { return false }
            default: readText()
            }
        }
        return true
    }

    private mutating func readText() {
        let end = bytes[index...].firstIndex { $0 == UInt8(ascii: "<") || $0 == UInt8(ascii: "&") } ?? bytes.count
        text += bytes[index..<end]
        index = end
    }

    /// Takes the character at `index` as it is.
    private mutating func readOne() -> Bool {
        text.append(bytes[index])
        index += 1
        return true
    }

    // MARK: Tags

    private mutating func readTag() -> Bool {
        if has("<!--", at: index) { return skip(past: "-->", from: index + 2) }
        if has("<!", at: index) || has("<?", at: index) { return skip(past: ">", from: index) }
        let isEnd = has("</", at: index)
        let start = index + (isEnd ? 2 : 1)
        guard start < bytes.count, Self.isLetter(bytes[start]) else { return readOne() }
        let nameEnd = bytes[start...].firstIndex(where: Self.endsName) ?? bytes.count
        let name = String(bytes: bytes[start..<nameEnd], encoding: .utf8)?.lowercased() ?? ""
        guard let end = endOfTag(from: nameEnd) else { return false }
        index = end
        if !Self.inline.contains(name) { text.append(UInt8(ascii: " ")) }
        guard !isEnd, Self.hidden.contains(name) else { return true }
        while index < bytes.count {
            if has("</" + name, at: index) { return true }
            index = bytes[(index + 1)...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
        }
        return false
    }

    /// Where the tag is over: at a `>` that isn't in the value of an attribute.
    private func endOfTag(from start: Int) -> Int? {
        var position = start
        var quote: UInt8?
        var isValue = false
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == UInt8(ascii: ">") {
                return position
            } else if isValue, byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                quote = byte
                isValue = false
            } else if !Self.isSpace(byte) {
                isValue = byte == UInt8(ascii: "=")
            }
        }
        return nil
    }

    private mutating func skip(past end: StaticString, from start: Int) -> Bool {
        var position = start
        while position < bytes.count {
            if has("\(end)", at: position) {
                index = position + end.utf8CodeUnitCount
                return true
            }
            position += 1
        }
        return false
    }

    /// Whether `word`, in small letters, is at `position`, in letters of either kind.
    private func has(_ word: String, at position: Int) -> Bool {
        var position = position
        for byte in word.utf8 {
            guard position < bytes.count, Self.small(bytes[position]) == byte else { return false }
            position += 1
        }
        return true
    }

    // MARK: Characters written by name or number

    private mutating func readReference() -> Bool {
        let rest = bytes[(index + 1)...].prefix(32)
        if rest.first == UInt8(ascii: "#") { return readNumber(rest.dropFirst()) }
        let name = rest.prefix { Self.isLetter($0) || Self.isDigit($0) }
        // "AT&T" has an ordinary one.
        guard !name.isEmpty, name.endIndex < bytes.count, bytes[name.endIndex] == UInt8(ascii: ";") else {
            return readOne()
        }
        guard let character = Self.character(named: String(bytes: name, encoding: .utf8) ?? "") else { return false }
        text += Array(character.utf8)
        index = name.endIndex + 1
        return true
    }

    private mutating func readNumber(_ rest: ArraySlice<UInt8>) -> Bool {
        let isHex = rest.first.map(Self.small) == UInt8(ascii: "x")
        let digits = (isHex ? rest.dropFirst() : rest).prefix {
            Self.isDigit($0) || isHex && (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(Self.small($0))
        }
        guard !digits.isEmpty else { return readOne() }
        guard let value = UInt32(String(bytes: digits, encoding: .utf8) ?? "", radix: isHex ? 16 : 10),
            // Browsers take the numbers from 128 to 159 for other characters than Unicode does.
            value != 0, !(0x80...0x9F).contains(value), let scalar = Unicode.Scalar(value)
        else { return false }
        text += Array(String(scalar).utf8)
        index = digits.endIndex
        if index < bytes.count, bytes[index] == UInt8(ascii: ";") { index += 1 }
        return true
    }

    private static func character(named name: String) -> String? {
        if let character = named[name] { return character }
        guard let letter = name.first, let mark = accents[String(name.dropFirst())] else { return nil }
        return "\(letter)\(mark)"
    }

    // MARK: Bytes

    private static func small(_ byte: UInt8) -> UInt8 {
        // The capitals of ASCII.
        (0x41...0x5A).contains(byte) ? byte + 32 : byte
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(small(byte))
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    private static func endsName(_ byte: UInt8) -> Bool {
        isSpace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: ">")
    }
}
