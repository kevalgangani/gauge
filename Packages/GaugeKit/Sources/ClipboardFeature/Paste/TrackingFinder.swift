import Foundation

/// Tells whether the RTF or HTML of a link may hold a tracking parameter, in any address in it.
///
/// It doesn't read the markup, only undoes the ways it has of writing a character. When in doubt the answer is yes:
/// without the form only the styles are lost.
enum TrackingFinder {
    /// How often escapes are undone: an address in an address can have them in several layers.
    private static let layers = 3

    /// A listed name with a value, or one that follows the sign before a parameter.
    private static let pattern: String = {
        let names = LinkCleaner.names.sorted().joined(separator: "|")
        return "(?<![a-z0-9_-])(?:utm_[a-z0-9_.-]*|\(names))="
            + "|[?&;](?:utm_|(?:\(names))(?![a-z0-9_-]))"
    }()

    /// The names HTML has for the signs that matter here.
    private static let named: [(name: [UInt8], sign: UInt8)] = [
        (Array("&amp;".utf8), UInt8(ascii: "&")), (Array("&lowbar;".utf8), UInt8(ascii: "_")),
        (Array("&equals;".utf8), UInt8(ascii: "=")), (Array("&quest;".utf8), UInt8(ascii: "?")),
    ]

    /// Whether `data` may have one of the parameters ``LinkCleaner`` takes out.
    static func mayTrack(_ data: Data) -> Bool {
        guard data.count <= StyledText.sizeLimit else { return true }
        // Without the zeros, text with two bytes for each character reads like any other.
        var bytes = [UInt8](data.filter { $0 != 0 })
        for _ in 0..<layers {
            if hasName(bytes) { return true }
            let plain = unescaped(bytes)
            if plain == bytes { return false }
            bytes = plain
        }
        return hasName(bytes)
    }

    private static func hasName(_ bytes: [UInt8]) -> Bool {
        // A line can end in the middle of an address.
        let joined = bytes.filter { ![0x09, 0x0A, 0x0D].contains($0) }
        return [bytes, joined].contains { bytes in
            // One character for each byte, so any encoding with the signs of ASCII can be searched.
            guard let text = String(bytes: bytes, encoding: .isoLatin1) else { return true }
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    private static func unescaped(_ bytes: [UInt8]) -> [UInt8] {
        var plain: [UInt8] = []
        plain.reserveCapacity(bytes.count)
        var rest = bytes[...]
        while let first = rest.first {
            if let (sign, length) = escape(at: rest) {
                plain.append(sign)
                rest = rest.dropFirst(length)
            } else {
                plain.append(first)
                rest = rest.dropFirst()
            }
        }
        return plain
    }

    /// The character an escape at the start of `bytes` stands for, and how long it is there.
    private static func escape(at bytes: ArraySlice<UInt8>) -> (UInt8, Int)? {
        switch bytes.first {
        case UInt8(ascii: "%"): number(after: "%", in: bytes, radix: 16, digits: 2)
        case UInt8(ascii: "\\"):
            number(after: "\\'", in: bytes, radix: 16, digits: 2) ?? unicode(at: bytes)
        case UInt8(ascii: "&"):
            named.first { bytes.starts(with: $0.name) }.map { ($0.sign, $0.name.count) }
                ?? (number(after: "&#x", in: bytes, radix: 16) ?? number(after: "&#X", in: bytes, radix: 16)
                ?? number(after: "&#", in: bytes, radix: 10))
                .map { ($0.0, $0.1 + (bytes.dropFirst($0.1).first == UInt8(ascii: ";") ? 1 : 0)) }
        default: nil
        }
    }

    /// `\u95`, with the space that ends it and the character for programs that don't know it.
    private static func unicode(at bytes: ArraySlice<UInt8>) -> (UInt8, Int)? {
        guard let (sign, digits) = number(after: "\\u", in: bytes, radix: 10) else { return nil }
        var length = digits
        if bytes.dropFirst(length).first == UInt8(ascii: " ") { length += 1 }
        let next = bytes.dropFirst(length)
        if next.first == UInt8(ascii: "?") {
            length += 1
        } else if let other = number(after: "\\'", in: next, radix: 16, digits: 2) {
            length += other.1
        }
        return (sign, length)
    }

    /// The number of an ASCII character after `start`, with exactly `digits` of them if given, and the length of both.
    private static func number(
        after start: String, in bytes: ArraySlice<UInt8>, radix: Int, digits: Int? = nil
    ) -> (UInt8, Int)? {
        guard bytes.starts(with: start.utf8) else { return nil }
        let after = bytes.dropFirst(start.utf8.count).prefix(digits ?? 16)
        let found = after.prefix { Character(UnicodeScalar($0)).hexDigitValue.map { $0 < radix } ?? false }
        guard digits == nil || found.count == digits,
            let text = String(bytes: found, encoding: .ascii), let value = UInt8(text, radix: radix),
            (1..<128).contains(value)
        else { return nil }
        return (value, start.utf8.count + found.count)
    }
}
