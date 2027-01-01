import Foundation

/// Goes through the bytes of a page once, and keeps what the tags of its head say.
///
/// Bytes will do for all encodings used on the web but those ``PageEncoding`` changes first: the signs that make tags
/// are never a part of another character.
struct PageScanner {
    /// The values of the tags that matter, in order, by the name of the meta tag or the kind of link.
    private(set) var found: [String: [ArraySlice<UInt8>]] = [:]
    /// Whether the head ends in these bytes, so that no more of the page is needed.
    private(set) var hasHeadEnd = false
    /// What the page says it is written in.
    private(set) var encoding: String.Encoding?

    /// The longest address that is kept, in bytes, and how much of a title. Written by number, each of the scalars
    /// ``PageTags`` keeps takes about ten.
    private static let longest = 8_192
    private static let longestTitle = 16_384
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
                if name() == "head" {
                    hasHeadEnd = true
                    return
                }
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
        let isTitle = name.hasSuffix("title")
        guard var value, isTitle || value.count <= Self.longest, !value.allSatisfy(Self.isSpace),
            found[name, default: []].count < Self.mostOfEach
        else { return }
        if value.count > Self.longestTitle {
            // Not in the middle of a character of UTF-8, which has three more bytes at most.
            let end = value.startIndex + Self.longestTitle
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
