import Foundation

/// The words that keep a text from being saved, ready to be looked for in any case.
struct ListedWords {
    private let words: [String]
    /// The same without spaces, for those that have some.
    private let joined: [String]

    init(_ words: [String]) {
        self.words = words.map { Self.comparable($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        joined = self.words.filter { $0.contains(" ") }.map(Self.withoutSpaces)
    }

    var isEmpty: Bool { words.isEmpty }

    /// Whether one of the words is in `text`.
    func areIn(_ text: String) -> Bool { Self.hasOne(of: words, in: Self.comparable(text)) }

    /// Whether one of the words may be in `text`, which lost its markup: where there was some, nobody can tell
    /// whether a space was seen. So spaces don't count for a word with spaces in it.
    func mayBeIn(_ text: String) -> Bool {
        let text = Self.comparable(text)
        return Self.hasOne(of: words, in: text)
            || !joined.isEmpty && Self.hasOne(of: joined, in: Self.withoutSpaces(text))
    }

    private static func hasOne(of words: [String], in text: String) -> Bool {
        // Searching a Swift string itself takes many times longer.
        let text = text as NSString
        return words.contains { text.range(of: $0, options: .caseInsensitive).location != NSNotFound }
    }

    private static func withoutSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "")
    }

    /// `text` with one space wherever it has space of any kind, and without characters nobody sees, such as soft
    /// hyphens.
    private static func comparable(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        result.reserveCapacity(text.utf8.count)
        var isAfterSpace = false
        for scalar in text.unicodeScalars {
            let isSpace =
                scalar.isASCII
                ? scalar.value == 0x20 || (0x09...0x0D).contains(scalar.value) : scalar.properties.isWhitespace
            if isSpace {
                if !isAfterSpace { result.append(" ") }
                isAfterSpace = true
            } else if scalar.isASCII || !scalar.properties.isDefaultIgnorableCodePoint {
                result.append(scalar)
                isAfterSpace = false
            }
        }
        return String(result)
    }
}
