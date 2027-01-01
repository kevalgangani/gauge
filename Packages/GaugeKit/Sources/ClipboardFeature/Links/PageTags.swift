import Foundation

/// What a page says about itself in its head: its title, and where its pictures and icons are.
///
/// Anyone can have written the page, and it can end anywhere. It is read once from start to end, and nothing in it is
/// run or fetched. The addresses are only http or https ones; whether they may be asked is for ``LinkPolicy`` to say.
struct PageTags: Equatable, Sendable {
    /// As plain text on one line, of at most 300 characters.
    var title: String?
    /// The best first, ``most`` at most.
    var images: [URL]
    /// The best first, ``most`` at most and then `/favicon.ico`, which most sites have without saying so.
    var icons: [URL]

    /// The most pictures, and the most icons, that are taken from a page.
    static let most = 5
    private static let longestTitle = 300
    /// The most bytes of a page that are read.
    private static let limit = 1 << 20

    /// Reads the start of the page at `page`. `contentType` is the header of that name.
    init(html: Data, contentType: String?, page: URL) {
        let content = PageEncoding.prepare(Array(html.prefix(Self.limit)), contentType: contentType)
        let scanner = PageScanner(content.bytes)
        let encoding = content.encoding ?? scanner.encoding

        func texts(_ names: [String]) -> [String] {
            names.flatMap { scanner.found[$0] ?? [] }.map { PageCharacters.decoded(PageEncoding.text($0, encoding)) }
        }
        func addresses(_ names: [String], from base: URL) -> [URL] {
            var result: [URL] = []
            for address in texts(names).compactMap({ Self.address($0, from: base) })
            where result.count < Self.most && !result.contains(address) {
                result.append(address)
            }
            return result
        }
        let base = addresses(["base"], from: page).first ?? page
        title = texts(["og:title", "twitter:title", "title"]).lazy.map(Self.line).first { !$0.isEmpty }
        images = addresses(["og:image:secure_url", "og:image", "twitter:image"], from: base)
        icons = addresses(["apple-touch-icon", "icon"], from: base)
        if let usual = Self.address("/favicon.ico", from: page), !icons.contains(usual) { icons.append(usual) }
    }

    /// What can't be seen but makes the text after it run in the other direction.
    private static let turns = Set<UInt32>(0x202A...0x202E).union(0x2066...0x2069)

    /// `text` on one line, without what changes how the rest looks, and cut to its length.
    private static func line(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var hasSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                hasSpace = !result.isEmpty
            } else if scalar.properties.generalCategory != .control, !turns.contains(scalar.value) {
                if hasSpace { result.append(" ") }
                hasSpace = false
                result.append(scalar)
            }
        }
        return String(String(result).prefix(longestTitle))
    }

    private static func address(_ text: String, from base: URL) -> URL? {
        // Browsers leave these out, also in the middle.
        let text = text.filter { !$0.isNewline && $0 != "\t" }.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let url = URL(string: text, relativeTo: base)?.absoluteURL,
            ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}

/// Goes through the bytes of a page once, and keeps what the tags of its head say.
///
/// Bytes will do for all encodings used on the web but those ``PageEncoding`` changes first: the signs that make tags
/// are never a part of another character.
private struct PageScanner {
    /// The values of the tags that matter, in order, by the name of the meta tag or the kind of link.
    private(set) var found: [String: [ArraySlice<UInt8>]] = [:]
    /// What the page says it is written in.
    private(set) var encoding: String.Encoding?

    /// The longest value that is kept, in bytes.
    private static let longest = 8_192
    /// How many of each are kept. Some will turn out to be of no use.
    private static let mostOfEach = 20
    private static let metas = ["og:title", "twitter:title", "og:image:secure_url", "og:image", "twitter:image"]
    private static let attributes = ["charset", "content", "href", "http-equiv", "name", "property", "rel"]
    /// Elements in which tags are only text, or count for nothing.
    private static let closed: Set<String> = [
        "iframe", "noembed", "noframes", "script", "style", "template", "textarea", "title", "xmp",
    ]
    /// Elements that are never in the head. What follows them isn't about the page.
    private static let ofBody: Set<String> = ["body", "plaintext", "svg"]

    private let bytes: [UInt8]
    private var index = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
        while skip(to: UInt8(ascii: "<")) {
            if has("<!--") {
                skipComment()
            } else if let next = byte(at: index + 1), Self.isLetter(next) {
                index += 1
                readTag()
            } else if has("</"), let next = byte(at: index + 2), Self.isLetter(next) {
                index += 2
                if name() == "head" { return }
                _ = readAttributes(keeping: false)
            } else if has("<!") || has("<?") || has("</") {
                _ = skip(to: UInt8(ascii: ">"))
            } else {
                index += 1
            }
        }
    }

    // MARK: Tags

    private mutating func readTag() {
        let name = name()
        let isKept = ["meta", "link", "base"].contains(name)
        guard !Self.ofBody.contains(name), let values = readAttributes(keeping: isKept) else {
            index = bytes.count
            return
        }
        switch name {
        case "meta": readMeta(values)
        case "link":
            let kinds = Self.word(values["rel"]).split(whereSeparator: \.isWhitespace)
            for kind in ["apple-touch-icon", "icon"] where kinds.contains(Substring(kind)) {
                keep(values["href"], as: kind)
            }
        case "base": keep(values["href"], as: name)
        default: if Self.closed.contains(name) { readContent(of: name) }
        }
    }

    private mutating func readMeta(_ values: [String: ArraySlice<UInt8>]) {
        if encoding == nil {
            var label = Self.word(values["charset"])
            if label.isEmpty, Self.word(values["http-equiv"]) == "content-type" {
                label = PageEncoding.label(in: Self.word(values["content"])) ?? ""
            }
            encoding = PageEncoding.named(label)
            // It was read as ASCII to get here, so it can't be.
            if let found = encoding, PageEncoding.isWide(found) { encoding = .utf8 }
        }
        let names = [Self.word(values["property"]), Self.word(values["name"])]
        if let name = names.first(where: Self.metas.contains) { keep(values["content"], as: name) }
    }

    private mutating func keep(_ value: ArraySlice<UInt8>?, as name: String) {
        // A title is cut later anyway. An address that is cut is another one.
        guard var value, value.count <= Self.longest || name.hasSuffix("title"), !value.allSatisfy(Self.isSpace),
            found[name, default: []].count < Self.mostOfEach
        else { return }
        if value.count > Self.longest {
            // Not in the middle of a character of UTF-8, which has three more bytes at most.
            let end = value.startIndex + Self.longest
            value = value[..<((end - 3...end).last { bytes[$0] & 0xC0 != 0x80 } ?? end)]
        }
        found[name, default: []].append(value)
    }

    /// Goes past the element `name`, in which only its own end counts.
    private mutating func readContent(of name: String) {
        let start = index
        while skip(to: UInt8(ascii: "<")) {
            let end = index + 2 + name.utf8.count
            if has("</" + name), let next = byte(at: end), Self.endsName(next) {
                if name == "title" { keep(bytes[start..<index], as: name) }
                // The end tag is read with the others.
                return
            }
            index += 1
        }
    }

    private mutating func skipComment() {
        index += 4
        // Browsers take these for whole comments.
        if has(">") || has("->") { return }
        while skip(to: UInt8(ascii: "-")) {
            if has("-->") || has("--!>") { return }
            index += 1
        }
    }

    /// The name of a tag in small letters, or nothing for one longer than all that matter.
    private mutating func name() -> String {
        let start = index
        skip { !Self.endsName($0) }
        return index - start <= 10 ? Self.word(bytes[start..<index]) : ""
    }

    /// Goes past the end of a tag as the HTML standard says, and returns the first value of each attribute that
    /// matters, or none of them. Nil if the page ends before the tag does.
    private mutating func readAttributes(keeping: Bool) -> [String: ArraySlice<UInt8>]? {
        var values: [String: ArraySlice<UInt8>] = [:]
        while true {
            skip { Self.isSpace($0) || $0 == UInt8(ascii: "/") }
            guard let first = byte(at: index) else { return nil }
            if first == UInt8(ascii: ">") {
                index += 1
                return values
            }
            let start = index
            index += 1
            skip { !Self.endsName($0) && $0 != UInt8(ascii: "=") }
            let name = keeping && index - start <= 10 ? Self.word(bytes[start..<index]) : ""
            skip(while: Self.isSpace)
            guard has("=") else { continue }
            index += 1
            guard let value = readValue() else { return nil }
            if Self.attributes.contains(name), values[name] == nil { values[name] = value }
        }
    }

    /// What follows a `=`: up to the same quote, or without one up to a space or the end of the tag.
    private mutating func readValue() -> ArraySlice<UInt8>? {
        skip(while: Self.isSpace)
        guard let quote = byte(at: index), quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") else {
            let start = index
            skip { !Self.isSpace($0) && $0 != UInt8(ascii: ">") }
            return bytes[start..<index]
        }
        index += 1
        let start = index
        guard skip(to: quote) else { return nil }
        defer { index += 1 }
        return bytes[start..<index]
    }

    // MARK: Bytes

    private func byte(at index: Int) -> UInt8? { index < bytes.count ? bytes[index] : nil }

    private mutating func skip(while isSkipped: (UInt8) -> Bool) {
        while index < bytes.count, isSkipped(bytes[index]) { index += 1 }
    }

    /// Goes to the next `byte`, or to the end if there is none.
    private mutating func skip(to byte: UInt8) -> Bool {
        index = bytes[index...].firstIndex(of: byte) ?? bytes.count
        return index < bytes.count
    }

    /// Whether `word`, in small letters, comes next, in letters of either kind.
    private func has(_ word: String) -> Bool {
        var position = index
        for expected in word.utf8 {
            guard let byte = byte(at: position), Self.small(byte) == expected else { return false }
            position += 1
        }
        return true
    }

    /// A name or a list of them: short, in small letters and without space around it.
    private static func word(_ value: ArraySlice<UInt8>?) -> String {
        guard let value, value.count <= 200 else { return "" }
        return (String(bytes: value.map(small), encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func small(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte + 32 : byte }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(small(byte)) }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x09 || byte == 0x0D || byte == 0x0C
    }

    private static func endsName(_ byte: UInt8) -> Bool {
        isSpace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: ">")
    }
}

/// Finds out what a page is written in, and reads it.
private enum PageEncoding {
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
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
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
private enum PageCharacters {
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
