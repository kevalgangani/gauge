import Foundation

/// A name made ready to be searched: without capitals, accents or punctuation, with the places
/// where its words start.
struct SearchableName: Sendable {
    let text: String
    /// Where each word starts in ``text``.
    private let wordStarts: [String.Index]

    init(_ name: String) {
        let text = Self.folded(name)
        var starts: [String.Index] = []
        // The system finds the words, also in languages that write no spaces between them.
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            starts.append(word.lowerBound)
        }
        self.text = text
        self.wordStarts = starts
    }

    /// `text` as names and queries are compared.
    static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // "St. John's" is found by "st johns".
        let kept = plain.filter { !".'’".contains($0) }
        return kept.split { $0.isWhitespace || $0 == "-" || $0 == "_" }.joined(separator: " ")
    }

    /// Whether any word after the first starts `query`, which is ``folded(_:)``.
    func hasLaterWord(startingWith query: String) -> Bool {
        wordStarts.dropFirst().contains { text[$0...].hasPrefix(query) }
    }
}
