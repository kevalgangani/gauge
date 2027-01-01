import Foundation

/// Finds out what a page is written in, and reads it.
enum PageEncoding {
    /// Old names that browsers take for a larger encoding with more signs, as most pages with them need.
    private static let larger = [
        "iso-8859-1": "windows-1252", "latin1": "windows-1252", "us-ascii": "windows-1252", "ascii": "windows-1252",
        "iso-8859-9": "windows-1254", "shift_jis": "windows-31j", "shift-jis": "windows-31j", "gb2312": "gb18030",
        "gbk": "gb18030", "euc-kr": "ks_c_5601-1987",
    ]

    /// The bytes to read, and their encoding if the page itself has no say in it.
    static func prepare(_ bytes: [UInt8], contentType: String?) -> (bytes: [UInt8], encoding: String.Encoding?) {
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return (Array(bytes.dropFirst(3)), .utf8) }
        if bytes.starts(with: [0xFE, 0xFF]) { return (narrow(bytes.dropFirst(2), isBigEndian: true), .utf8) }
        if bytes.starts(with: [0xFF, 0xFE]) { return (narrow(bytes.dropFirst(2), isBigEndian: false), .utf8) }
        let encoding = contentType.flatMap { label(in: $0.lowercased()) }.flatMap(named)
        if let encoding, isWide(encoding) {
            return (narrow(bytes[...], isBigEndian: encoding == .utf16BigEndian), .utf8)
        }
        // In this one a `<` can be a part of a letter.
        if encoding == .iso2022JP, let text = String(bytes: bytes, encoding: .iso2022JP) {
            return (Array(text.utf8), .utf8)
        }
        return (bytes, encoding)
    }

    /// UTF-16 as UTF-8. Half a character at the end is left out.
    private static func narrow(_ bytes: ArraySlice<UInt8>, isBigEndian: Bool) -> [UInt8] {
        let units = stride(from: bytes.startIndex, to: bytes.endIndex - 1, by: 2).map { index in
            UInt16(bytes[index + (isBigEndian ? 0 : 1)]) << 8 | UInt16(bytes[index + (isBigEndian ? 1 : 0)])
        }
        return Array(String(decoding: units, as: UTF16.self).utf8)
    }

    static func isWide(_ encoding: String.Encoding) -> Bool {
        [.utf16, .utf16LittleEndian, .utf16BigEndian].contains(encoding)
    }

    /// What follows `charset=` in `type`, which is in small letters.
    static func label(in type: String) -> String? {
        type.firstMatch(of: /charset\s*=\s*["']?([^"';\s]+)/).map { String($0.1) }
    }

    static func named(_ label: String) -> String.Encoding? {
        guard !label.isEmpty else { return nil }
        let code = CFStringConvertIANACharSetNameToEncoding((larger[label] ?? label) as CFString)
        guard code != kCFStringEncodingInvalidId else { return nil }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
        return isWide(encoding) || isLikeASCII(encoding) ? encoding : nil
    }

    /// Whether the signs of tags, and plain letters, are the same bytes in `encoding`. They aren't in UTF-7 and UTF-32,
    /// nor in those of mainframes, and browsers know none of them.
    private static func isLikeASCII(_ encoding: String.Encoding) -> Bool {
        // not a text: a tag
        let signs = "<a b=\"c\" D='0'>&#1;+AGE-</a>"
        return String(bytes: Array(signs.utf8), encoding: encoding) == signs
    }

    /// `bytes` as text. Without an encoding it is UTF-8 if it can be, and otherwise what old pages in Europe have.
    static func text(_ bytes: ArraySlice<UInt8>, _ encoding: String.Encoding?) -> String {
        if let text = String(bytes: bytes, encoding: encoding ?? .utf8) { return text }
        return partly(bytes, encoding ?? .windowsCP1252)
    }

    /// Reads character by character, with a mark for each byte that is none.
    private static func partly(_ bytes: ArraySlice<UInt8>, _ encoding: String.Encoding) -> String {
        var rest = bytes
        var text = ""
        while !rest.isEmpty {
            let next = (1...min(4, rest.count)).lazy.compactMap { length in
                String(bytes: rest.prefix(length), encoding: encoding).map { (length, $0) }
            }.first
            text += next?.1 ?? "\u{FFFD}"
            rest = rest.dropFirst(next?.0 ?? 1)
        }
        return text
    }
}

/// Reads the characters that HTML writes by name or number.
enum PageCharacters {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ndash": "\u{2013}",
        "mdash": "\u{2014}", "hellip": "\u{2026}", "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}",
        "rdquo": "\u{201D}", "laquo": "«", "raquo": "»", "bull": "\u{2022}", "middot": "·", "copy": "©", "reg": "®",
        // not a text: letters of Danish and Norwegian
        "trade": "™", "euro": "€", "deg": "°", "szlig": "ß", "aelig": "æ", "AElig": "Æ", "oslash": "ø", "Oslash": "Ø",
    ]
    /// The ends of names such as `eacute`, with the mark that goes on the letter.
    private static let accents = [
        "acute": "\u{301}", "grave": "\u{300}", "circ": "\u{302}", "uml": "\u{308}", "tilde": "\u{303}",
        "cedil": "\u{327}", "ring": "\u{30A}", "caron": "\u{30C}",
    ]

    /// `text` with them as they are meant. A name that isn't known stays as it is, as does one without its semicolon:
    /// in an address it is a part of the query.
    static func decoded(_ text: String) -> String {
        let parts = text.split(separator: "&", omittingEmptySubsequences: false)
        return parts.dropFirst().reduce(into: String(parts.first ?? "")) { result, part in
            if part.first == "#", let (character, rest) = numbered(part.dropFirst()) {
                result += character + rest
            } else if let end = part.prefix(12).firstIndex(of: ";"), let character = character(String(part[..<end])) {
                result += character + part[part.index(after: end)...]
            } else {
                result += "&" + part
            }
        }
    }

    private static func character(_ name: String) -> String? {
        if let character = named[name] { return character }
        guard let letter = name.first, let mark = accents[String(name.dropFirst())] else { return nil }
        return "\(letter)\(mark)".precomposedStringWithCanonicalMapping
    }

    /// The character `text` begins with the number of, as `39;` or `x27;`, and what comes after it.
    private static func numbered(_ text: Substring) -> (String, Substring)? {
        let isHex = text.first?.lowercased() == "x"
        let digits = text.dropFirst(isHex ? 1 : 0).prefix { $0.isASCII && (isHex ? $0.isHexDigit : $0.isNumber) }
        guard !digits.isEmpty else { return nil }
        let rest = text[digits.endIndex...]
        return (character(UInt32(digits, radix: isHex ? 16 : 10) ?? 0), rest.first == ";" ? rest.dropFirst() : rest)
    }

    private static func character(_ number: UInt32) -> String {
        // Browsers take these for the signs Windows has there.
        let sign = (0x80...0x9F).contains(number) ? String(bytes: [UInt8(number)], encoding: .windowsCP1252) : nil
        return sign ?? String(number == 0 ? "\u{FFFD}" : Unicode.Scalar(number) ?? "\u{FFFD}")
    }
}
