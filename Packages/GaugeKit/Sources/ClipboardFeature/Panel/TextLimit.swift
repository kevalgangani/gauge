import Foundation

/// How long a text may be that is laid out in the panel. What takes long is a line without an end, as it is laid out
/// whole for each key.
///
/// Both limits were measured, in a build without optimizing on a fast Mac. At them a key took at most 54 ms in every
/// script that was tried, and 80 ms in five million characters of short Arabic lines. A slower Mac takes longer.
enum TextLimit {
    /// The most characters, as UTF-16 counts them.
    static let all = 5_000_000
    /// The most in one line, if they are as quick to lay out as letters of Latin.
    static let line = 30_000

    /// What a text takes, a character after the other.
    private struct Count {
        private var all = 0
        private var line = 0

        /// Takes one more. False once it is too much.
        mutating func add(_ character: Unicode.Scalar) -> Bool {
            let length = character.value > 0xFFFF ? 2 : 1
            all += length
            switch character {
            case "\n", "\r", "\u{2029}": line = 0
            default: line += length * TextLimit.cost(of: character)
            }
            return all <= TextLimit.all && line <= TextLimit.line
        }
    }

    /// How many letters of Latin take as long as `character`.
    private static func cost(of character: Unicode.Scalar) -> Int {
        switch character.value {
        // A tab, whose place is looked up, and accents that are put on the letter before them.
        case 0x09, 0x0300...0x036F: 4
        // Latin, Greek, Cyrillic, signs, Chinese, Japanese and Korean.
        case ..<0x0590, 0x2000..<0xD800: 1
        // Thai, Lao, Tibetan, Burmese, Khmer and their neighbors: where a word ends is looked up in a dictionary.
        case 0x0E00..<0x10A0, 0x1780..<0x1800, 0x1950..<0x19E0, 0x1A20..<0x1AB0: 6
        // Letters that join, such as those of Arabic and Hindi, and emoji.
        default: 4
        }
    }

    /// Whether `text` takes too long to be edited.
    static func isTooLong(_ text: String) -> Bool {
        // No character of UTF-16 has more than three bytes, and how many there are is known.
        if text.utf8.count > all * 3 { return true }
        var count = Count()
        return !text.unicodeScalars.allSatisfy { count.add($0) }
    }

    /// The same, away from the main thread.
    @concurrent static func check(_ text: String) async -> Bool { isTooLong(text) }

    /// Whether `text`, which isn't too long, still isn't with `new` in `place`. Looks only at the line that changes.
    static func fits(_ new: String, in text: NSString, at place: NSRange) -> Bool {
        guard text.length - place.length + new.utf16.count <= all else { return false }
        let old = text.paragraphRange(for: place)
        let before = NSRange(location: old.location, length: place.location - old.location)
        let after = NSRange(location: place.upperBound, length: old.upperBound - place.upperBound)
        // The line after a deleted end of a line is joined to it.
        let isOpen = after.length == 0 && old.upperBound < text.length
        let next = isOpen ? text.paragraphRange(for: NSRange(location: old.upperBound, length: 0)) : after
        var count = Count()
        return [text.substring(with: before), new, text.substring(with: next)].allSatisfy { part in
            part.unicodeScalars.allSatisfy { count.add($0) }
        }
    }

    /// The beginning of `text` for reading: at most `most` characters, and never more of a line than can be laid out.
    @concurrent static func beginning(of text: String, most: Int) async -> (text: String, isWhole: Bool) {
        var beginning = text.prefix(most)
        var count = Count()
        if let end = beginning.unicodeScalars.indices.first(where: { !count.add(beginning.unicodeScalars[$0]) }) {
            // Not within a character.
            beginning = beginning[..<text.rangeOfComposedCharacterSequence(at: end).lowerBound]
        }
        return (String(beginning), beginning.endIndex == text.endIndex)
    }
}
