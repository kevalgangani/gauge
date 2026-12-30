import CoreGraphics

/// Puts lines together that have Hindi and English words.
///
/// macOS's text recognition decides for each line which language it is in. In a line of mostly English words
/// it then often takes a Hindi one for Latin letters, as "alușt" for "खोपड़ी". Told that the text is Hindi it
/// reads those words, but leaves out lines without any, and mistakes some of the English: "।" for "|". So the
/// Hindi words come from such a reading, and the others from one in English. The rupee sign is only known to the
/// Hindi one as well.
enum HindiLines {
    /// Whether `text` has a word of Hindi, or of another language in its script, and not a stray letter only; or a
    /// rupee sign.
    static func hasHindi(_ text: String) -> Bool {
        text.contains("₹") || text.unicodeScalars.lazy.filter(isHindi).prefix(2).count == 2
    }

    /// `lines`, with each one that `hindi` has too, and with Hindi words, put together anew from that and `english`.
    static func corrected(
        _ lines: [ReadText.Line], hindi: [ReadText.Line], english: [ReadText.Line]
    ) -> [ReadText.Line] {
        var corrected = lines
        for line in hindi where hasHindi(line.text) {
            let same = corrected.indices.filter { isPart(corrected[$0], of: line) }
            let width = same.map { corrected[$0].frame }.reduce(CGRect.null) { $0.union($1) }.width
            guard let first = same.first, line.frame.width > width * 0.9,
                !same.contains(where: { isInAnotherScript(corrected[$0].text) })
            else { continue }
            let words = english.filter { isPart($0, of: line) }.sorted { $0.frame.minX < $1.frame.minX }
            let text = words.map(\.text).joined(separator: " ")
            let whole = merged(hindi: line.text, english: text)
            // Of a long line that reading can be little more than single letters.
            guard single(whole) < single(text) + 3 else { continue }
            corrected[first] = ReadText.Line(text: whole, frame: line.frame)
            for index in same.dropFirst().reversed() { corrected.remove(at: index) }
        }
        return corrected
    }

    /// How many letters stand alone in `text`, those of Hindi left out.
    private static func single(_ text: String) -> Int {
        text.split(separator: " ").count { $0.count == 1 && $0.first?.isLetter == true && !isOnlyInHindi($0) }
    }

    /// The line that reads `hindi` in Hindi and `english` in English.
    static func merged(hindi: String, english: String) -> String {
        let others = english.split(separator: " ").map(String.init)
        let words = joined(hindi.split(separator: " ").map(String.init), as: others)
        var whole: [String] = []
        // Between two words that both have, each has its own reading of the same.
        var (start, otherStart) = (0, 0)
        for (index, other) in pairs(words, others) + [(words.count, others.count)] {
            whole += merged(words[start..<index], others[otherStart..<other])
            if index < words.count {
                // After a Hindi word it can be the full stop it looks like.
                let isFullStop = words[index] == "।" && index > 0 && isOnlyInHindi(words[index - 1])
                whole.append(isFullStop ? words[index] : others[other])
            }
            (start, otherStart) = (index + 1, other + 1)
        }
        return whole.joined(separator: " ")
    }

    private static func merged(_ words: ArraySlice<String>, _ others: ArraySlice<String>) -> [String] {
        guard !others.isEmpty else { return Array(words) }
        guard words.contains(where: isOnlyInHindi) else { return Array(others) }
        guard words.count == others.count else { return Array(words) }
        return zip(words, others).map { isOnlyInHindi($0) ? $0 : $1 }
    }

    /// `words`, with those together again that are one of `others` in pieces.
    private static func joined(_ words: [String], as others: [String]) -> [String] {
        let wholes = Dictionary(others.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var (joined, index) = ([String](), 0)
        while index < words.count {
            let ends = (index + 1..<words.count).prefix(20).reversed()
            let end = ends.first { wholes[words[index...$0].joined().lowercased()] != nil }
            joined.append(end.flatMap { wholes[words[index...$0].joined().lowercased()] } ?? words[index])
            index = (end ?? index) + 1
        }
        return joined
    }

    /// The longest row of words that both have in this order, as their places in each.
    private static func pairs(_ words: [String], _ others: [String]) -> [(Int, Int)] {
        let (keys, otherKeys) = (words.map(key), others.map(key))
        var lengths = Array(repeating: Array(repeating: 0, count: others.count + 1), count: words.count + 1)
        for index in words.indices.reversed() {
            for other in others.indices.reversed() {
                lengths[index][other] =
                    keys[index] == otherKeys[other]
                    ? lengths[index + 1][other + 1] + 1 : max(lengths[index + 1][other], lengths[index][other + 1])
            }
        }
        var (index, other, pairs) = (0, 0, [(Int, Int)]())
        while index < words.count, other < others.count {
            if keys[index] == otherKeys[other] {
                pairs.append((index, other))
                (index, other) = (index + 1, other + 1)
            } else if lengths[index + 1][other] >= lengths[index][other + 1] {
                index += 1
            } else {
                other += 1
            }
        }
        return pairs
    }

    /// The same for words that differ only in what is easily mistaken.
    private static func key(_ word: String) -> String {
        // not a text: signs and letters that look alike.
        ["।", "|", "I", "l"].contains(word) ? "|" : word.lowercased()
    }

    /// Whether `line` is on the same line as `whole`, and not beside it.
    private static func isPart(_ line: ReadText.Line, of whole: ReadText.Line) -> Bool {
        let (frame, all) = (line.frame, whole.frame)
        guard abs(frame.midY - all.midY) < min(frame.height, all.height) / 2 else { return false }
        let shared = min(frame.maxX, all.maxX) - max(frame.minX, all.minX)
        return shared > min(frame.width, all.width) / 2
    }

    /// A letter or a sign of the script of Hindi. The full stops look like other scripts' lines.
    private static func isHindi(_ scalar: Unicode.Scalar) -> Bool {
        (0x900...0x97F).contains(scalar.value) && scalar != "।" && scalar != "॥"
    }

    /// Whether only the Hindi reading can be right about `word`.
    private static func isOnlyInHindi(_ word: some StringProtocol) -> Bool {
        word.contains("₹") || word.unicodeScalars.contains(where: isHindi)
    }

    /// Whether most letters of `text` are neither Hindi nor Latin, which are mistaken for each other.
    private static func isInAnotherScript(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        let isLatin: (Unicode.Scalar) -> Bool = { $0.value < 0x370 || (0x1E00...0x1EFF).contains($0.value) }
        return letters.count { !isLatin($0) && !isHindi($0) } * 2 > letters.count
    }
}
