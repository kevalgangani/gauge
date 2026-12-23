import Foundation

/// A name made ready to be searched: without capitals, accents or punctuation, with the places
/// where its words start.
struct SearchableName: Sendable {
    let text: String
    /// ``text`` from each later word on, also from a word joined by an apostrophe.
    private let tails: [Substring]

    init(_ name: String) {
        text = Self.folded(name)
        // "Côte d'Ivoire" is found by "ivoire" too.
        let parted = Self.folded(name.replacing("'", with: " ").replacing("’", with: " "))
        tails = Self.tails(of: text) + (parted == text ? [] : Self.tails(of: parted))
    }

    /// `text` as names and queries are compared.
    static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // Marks that are often left out when typing: the Devanagari nukta, and the Arabic madda
        // and hamza over or under a letter.
        let left: Set<Unicode.Scalar> = ["\u{93C}", "\u{653}", "\u{654}", "\u{655}"]
        let bare = String(
            String.UnicodeScalarView(
                plain.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !left.contains($0) }
            )
        ).precomposedStringWithCanonicalMapping
        // "St. John's" is found by "st johns", and "Trinidad & Tobago" by "trinidad and".
        let kept = bare.replacing("&", with: " and ").filter { !".'’".contains($0) }
        return kept.split { $0.isWhitespace || $0 == "-" || $0 == "_" }.joined(separator: " ")
    }

    private static func tails(of text: String) -> [Substring] {
        var tails: [Substring] = []
        // The system finds the words, also in languages that write no spaces between them.
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            if word.lowerBound != text.startIndex { tails.append(text[word.lowerBound...]) }
        }
        return tails
    }

    /// Whether any word after the first starts `query`, which is ``folded(_:)``.
    func hasLaterWord(startingWith query: String) -> Bool {
        tails.contains { $0.hasPrefix(query) }
    }

    /// Whether any word starts `query`, which is ``folded(_:)``.
    func hasWord(startingWith query: String) -> Bool {
        text.hasPrefix(query) || hasLaterWord(startingWith: query)
    }
}
