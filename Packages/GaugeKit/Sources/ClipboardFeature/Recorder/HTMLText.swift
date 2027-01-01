import Foundation

/// Takes the text out of HTML, going through the bytes once.
///
/// It gives up on everything it isn't sure to read as a browser does, rather than know all of HTML.
struct HTMLText {
    /// Elements with rules of their own for what is in them.
    private static let unread: Set<String> = [
        "iframe", "math", "noembed", "noframes", "plaintext", "script", "svg", "xmp",
    ]
    /// Elements with only text in them, where a tag or a comment is text as well.
    private static let onlyText: Set<String> = ["textarea", "title"]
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

    /// The names of ``named`` that browsers know without the semicolon too, as they do most letters with a mark.
    private static let openNames: Set<String> = [
        "amp", "lt", "gt", "quot", "nbsp", "shy", "laquo", "raquo", "middot", "copy", "reg", "deg", "szlig", "aelig",
        // not a text: letters of Danish and Norwegian
        "AElig", "oslash", "Oslash",
    ]

    private let bytes: [UInt8]
    private var index = 0
    private var text: [UInt8] = []

    /// The source and the text it shows; nil when that can't be told for sure.
    ///
    /// Tags leave nothing behind, so a word isn't split by one.
    static func texts(of data: Data) -> [String]? {
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let source = String(data: data, encoding: isWide ? .utf16 : .utf8) else { return nil }
        var bytes = Array(source.utf8)
        while bytes.last == 0 { bytes.removeLast() }
        // A zero or an escape means another encoding than it seems.
        guard !bytes.contains(where: { $0 == 0 || $0 == 0x1B }) else { return nil }
        var html = HTMLText(bytes)
        guard html.removeTags(), let shown = decoded(html.text, isStrict: true),
            let markup = decoded(bytes, isStrict: false)
        else { return nil }
        return [markup, shown]
    }

    private init(_ bytes: [UInt8]) { self.bytes = bytes }

    // MARK: Tags

    /// Whether all could be read.
    private mutating func removeTags() -> Bool {
        while index < bytes.count {
            let tag = bytes[index...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
            text += bytes[index..<tag]
            index = tag
            if index < bytes.count, !removeTag() { return false }
        }
        return true
    }

    private mutating func removeTag() -> Bool {
        if has("<!--", at: index) { return removeComment() }
        if has("<!", at: index) || has("<?", at: index) { return skip(past: UInt8(ascii: ">")) }
        let isEnd = has("</", at: index)
        let start = index + (isEnd ? 2 : 1)
        guard start < bytes.count, Self.isLetter(bytes[start]) else {
            // "1 < 2" has an ordinary one.
            text.append(bytes[index])
            index += 1
            return !isEnd
        }
        index = bytes[start...].firstIndex(where: Self.endsName) ?? bytes.count
        guard let name = String(bytes: bytes[start..<index].map(Self.small), encoding: .utf8), skipAttributes() else {
            return false
        }
        return isEnd || readContent(of: name)
    }

    /// Whether what follows the start of the element `name` can be read as usual. Styles are passed over.
    private mutating func readContent(of name: String) -> Bool {
        guard !Self.unread.contains(name) else { return false }
        if Self.onlyText.contains(name) {
            guard let next = bytes[index...].firstIndex(of: UInt8(ascii: "<")) else { return false }
            return hasEnd(of: name, at: next)
        }
        guard name == "style" else { return true }
        while let next = bytes[index...].firstIndex(of: UInt8(ascii: "<")) {
            index = next
            if hasEnd(of: name, at: next) { return true }
            index += 1
        }
        return false
    }

    private func hasEnd(of name: String, at position: Int) -> Bool {
        let end = position + 2 + name.utf8.count
        return has("</" + name, at: position) && end < bytes.count && Self.endsName(bytes[end])
    }

    /// Passes over a comment. Browsers end some earlier than at `-->`; those aren't read.
    private mutating func removeComment() -> Bool {
        index += 4
        guard !has(">", at: index), !has("->", at: index) else { return false }
        while let next = bytes[index...].firstIndex(of: UInt8(ascii: "-")) {
            index = next
            if has("--!>", at: index) { return false }
            if has("-->", at: index) {
                index += 3
                return true
            }
            index += 1
        }
        return false
    }

    /// Goes past the end of a tag, as the HTML standard says: a `>` in quotes is part of a value, but quotes are
    /// only quotes right after a name and a `=`.
    private mutating func skipAttributes() -> Bool {
        while true {
            skip { Self.isSpace($0) || $0 == UInt8(ascii: "/") }
            guard index < bytes.count else { return false }
            if bytes[index] == UInt8(ascii: ">") {
                index += 1
                return true
            }
            index += 1
            skip { !Self.endsName($0) && $0 != UInt8(ascii: "=") }
            skip(while: Self.isSpace)
            guard has("=", at: index) else { continue }
            index += 1
            skip(while: Self.isSpace)
            if has("\"", at: index) || has("'", at: index) {
                let quote = bytes[index]
                index += 1
                guard skip(past: quote) else { return false }
            } else {
                skip { !Self.isSpace($0) && $0 != UInt8(ascii: ">") }
            }
        }
    }

    private mutating func skip(while isSkipped: (UInt8) -> Bool) {
        while index < bytes.count, isSkipped(bytes[index]) { index += 1 }
    }

    private mutating func skip(past byte: UInt8) -> Bool {
        guard let end = bytes[index...].firstIndex(of: byte) else { return false }
        index = end + 1
        return true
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

    /// `bytes` with the characters that are written by name or number. One that isn't known stays as it is, or if
    /// `isStrict`, makes it nil, as does one without its semicolon.
    private static func decoded(_ bytes: [UInt8], isStrict: Bool) -> String? {
        var result: [UInt8] = []
        var index = 0
        while let start = bytes[index...].firstIndex(of: UInt8(ascii: "&")) {
            result += bytes[index..<start]
            let name = name(in: bytes[(start + 1)...])
            index = name.endIndex
            if name.isEmpty {
                result.append(bytes[start])
                continue
            }
            let next = index < bytes.count ? bytes[index] : nil
            let hasEnd = next == UInt8(ascii: ";")
            if hasEnd || !isStrict, let word = String(bytes: name, encoding: .utf8), let character = character(word),
                hasEnd || isKnownOpen(word, before: next)
            {
                result += Array(character.utf8)
                if hasEnd { index += 1 }
            } else if isStrict {
                return nil
            } else {
                result += bytes[start..<index]
            }
        }
        result += bytes[index...]
        return String(bytes: result, encoding: .utf8)
    }

    /// The name or number `bytes` begin with. A number ends at its last digit, whatever follows.
    private static func name(in bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        guard bytes.first == UInt8(ascii: "#") else { return bytes.prefix { isLetter($0) || isDigit($0) } }
        let number = bytes.dropFirst()
        let isHex = number.first.map(small) == UInt8(ascii: "x")
        let digits = number.dropFirst(isHex ? 1 : 0).prefix {
            isDigit($0) || isHex && (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(small($0))
        }
        return bytes[bytes.startIndex..<digits.endIndex]
    }

    /// Whether a browser takes `name` in an attribute for a character though `next` isn't a semicolon. With a `=` it
    /// is a part of an address.
    private static func isKnownOpen(_ name: String, before next: UInt8?) -> Bool {
        if name.hasPrefix("#") { return true }
        return next != UInt8(ascii: "=") && (named[name] == nil || openNames.contains(name))
    }

    /// The character for `eacute`, `#233` or `#xE9`.
    private static func character(_ name: String) -> String? {
        if let character = named[name] { return character }
        if name.hasPrefix("#") {
            let isHex = name.dropFirst().first?.lowercased() == "x"
            // Browsers take the numbers from 128 to 159 for other characters than Unicode does.
            guard let value = UInt32(name.dropFirst(isHex ? 2 : 1), radix: isHex ? 16 : 10), value != 0,
                !(0x80...0x9F).contains(value)
            else { return nil }
            return Unicode.Scalar(value).map { String($0) }
        }
        guard let letter = name.first, let mark = accents[String(name.dropFirst())] else { return nil }
        return "\(letter)\(mark)"
    }

    // MARK: Bytes

    private static func small(_ byte: UInt8) -> UInt8 {
        // The capitals of ASCII.
        (0x41...0x5A).contains(byte) ? byte + 32 : byte
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(small(byte)) }

    private static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }

    private static func isSpace(_ byte: UInt8) -> Bool { [0x20, 0x09, 0x0A, 0x0C, 0x0D].contains(byte) }

    private static func endsName(_ byte: UInt8) -> Bool {
        isSpace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: ">")
    }
}
