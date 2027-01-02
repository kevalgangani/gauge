import Foundation

/// What was copied. The words are saved with each item, so they never change.
enum ClipKind: String, CaseIterable, Sendable {
    case text, link, image, files, color

    /// What `text` is, and its main content: a color in one way of writing, an address without the space
    /// around it, and any other text as it is.
    static func find(in text: String) -> (kind: ClipKind, main: String) {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let color = color(word) { return (.color, color) }
        return isLink(word) ? (.link, word) : (.text, text)
    }

    /// Whether the whole of `word` is an address on the web.
    static func isLink(_ word: String) -> Bool {
        guard word.prefixMatch(of: /https?:\/\//.ignoresCase()) != nil, !word.contains(where: \.isWhitespace) else {
            return false
        }
        return URL(string: word)?.host()?.isEmpty == false
    }

    /// `#RGB`, `#RRGGBB` or `#RRGGBBAA` with every digit and in capitals.
    private static func color(_ word: String) -> String? {
        guard word.wholeMatch(of: /#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})/) != nil else { return nil }
        let digits = word.dropFirst().uppercased()
        return "#" + (digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : digits)
    }
}
