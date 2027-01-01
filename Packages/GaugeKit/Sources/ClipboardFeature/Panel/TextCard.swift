import SwiftUI

/// The start of a text, as many lines as fit.
struct TextCard: View {
    /// More than fits on the card, so that a long text costs no more than a short one.
    private static let limit = 600
    private static let padding: CGFloat = 12

    let text: String
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let isCode = CardText.looksLikeCode(text)
        // Empty lines at the start would leave the card blank. Spaces before the first letter are kept, as in code.
        let space = text.prefix(while: \.isWhitespace)
        let start = text[(space.lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex)...]
            .prefix(Self.limit)
        Text(verbatim: String(start))
            .font(isCode ? .system(size: 12, design: .monospaced) : .body)
            .lineSpacing(3)
            // No line is cut in two at the bottom.
            .lineLimit(isCode ? 10 : 9)
            .padding(Self.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Code is never written from right to left.
            .environment(\.layoutDirection, isCode ? .leftToRight : direction)
    }
}
