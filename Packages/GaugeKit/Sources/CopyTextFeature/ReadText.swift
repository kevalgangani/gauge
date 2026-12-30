import CoreGraphics
import Foundation

/// What was found in a picture: lines of text, in reading order, and what QR codes say.
struct ReadText: Codable, Equatable, Sendable {
    struct Line: Codable, Equatable, Sendable {
        let text: String
        /// Where it is, as parts of the picture's size, from its bottom left corner.
        let frame: CGRect
    }

    var lines: [Line] = []
    var codes: [String] = []

    /// What to put on the clipboard; nil when there is nothing. A code counts only without any text.
    func clipboardText(joinsLines: Bool) -> String? {
        let lines = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return codes.isEmpty ? nil : codes.joined(separator: "\n") }
        guard joinsLines else { return lines.map(\.text).joined(separator: "\n") }
        return zip(lines.dropFirst(), lines).reduce(into: lines[0].text) { text, pair in
            text += Self.separator(from: pair.1, to: pair.0) + pair.0.text
        }
    }

    /// The lines of `parts`, which are next to each other from left to right: what is beside a line goes on
    /// with it.
    static func joined(_ parts: [[Line]]) -> [Line] {
        guard var whole = parts.first else { return [] }
        for line in parts.dropFirst().joined() {
            let start = whole.lastIndex { start in
                start.frame.maxX <= line.frame.midX
                    && abs(start.frame.midY - line.frame.midY) < min(start.frame.height, line.frame.height) / 2
            }
            guard let start else {
                // Below the last line that is above it.
                let above = whole.lastIndex { $0.frame.midY > line.frame.midY }
                whole.insert(line, at: above.map { $0 + 1 } ?? 0)
                continue
            }
            let (first, next) = (whole[start].text.unicodeScalars.last, line.text.unicodeScalars.first)
            let isOneWord = first.map(isWrittenWithoutSpaces) ?? false && next.map(isWrittenWithoutSpaces) ?? false
            whole[start] = Line(
                text: whole[start].text + (isOneWord ? "" : " ") + line.text,
                frame: whole[start].frame.union(line.frame))
        }
        return whole
    }

    /// What stands between two lines that are joined: a break where a new paragraph or column begins, and
    /// nothing in scripts that are written without spaces.
    private static func separator(from line: Line, to next: Line) -> String {
        let gap = line.frame.minY - next.frame.maxY
        let height = min(line.frame.height, next.frame.height)
        if gap > height * 0.8 || next.frame.minY > line.frame.maxY { return "\n" }
        guard let last = line.text.unicodeScalars.last, let first = next.text.unicodeScalars.first else { return " " }
        return isWrittenWithoutSpaces(last) && isWrittenWithoutSpaces(first) ? "" : " "
    }

    /// Whether `scalar` is Chinese or Japanese. Korean has spaces between its words.
    private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF01...0xFF9F, 0x20000...0x323AF:
            true
        default: false
        }
    }
}
