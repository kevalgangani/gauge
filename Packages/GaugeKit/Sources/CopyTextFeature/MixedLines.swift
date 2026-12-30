import CoreGraphics

/// Puts lines together that have words of another script among English ones.
///
/// macOS's text recognition decides for each line which language it is in. In a line of mostly English words
/// it then often takes the others for Latin letters, as "alușt" for "खोपड़ी". Told of their language it reads
/// them, but may leave out lines without any, and mistakes some of the English: "।" for "|". So those words
/// come from such a reading, and the others from one in English.
enum MixedLines {
    /// A line as read in the language of a script.
    struct Reading {
        let script: MixedScript
        let line: ReadText.Line
        /// How sure macOS is of it, 1 being quite.
        var confidence: Float = 1
    }

    /// `lines`, with each one that `readings` have too, and with words in their script, put together anew from
    /// that and `english`. A line that several scripts claim goes to the one macOS is surest of, or else to the
    /// first of them.
    static func corrected(
        _ lines: [ReadText.Line], readings: [Reading], english: [ReadText.Line]
    ) -> [ReadText.Line] {
        var corrected = lines
        var done: [ReadText.Line] = []
        let surest = readings.enumerated().filter { $0.element.script.isIn($0.element.line.text) }
            .sorted { ($1.element.confidence, $0.offset) < ($0.element.confidence, $1.offset) }
        for (script, line) in surest.map({ ($0.element.script, $0.element.line) }) {
            if done.contains(where: { isPart($0, of: line) }) { continue }
            let same = corrected.indices.filter { isPart(corrected[$0], of: line) }
            let width = same.map { corrected[$0].frame }.reduce(CGRect.null) { $0.union($1) }.width
            guard let first = same.first, line.frame.width > width * 0.9,
                isBetter(line.text, than: same.map { corrected[$0].text }.joined(separator: " "), script)
            else { continue }
            let words = english.filter { isPart($0, of: line) }.sorted { $0.frame.minX < $1.frame.minX }
            let text = words.map(\.text).joined(separator: " ")
            let whole = merged(line.text, script, english: text)
            // Of a long line that reading can be little more than single letters.
            guard single(whole, script) < single(text, script) + 3 else { continue }
            corrected[first] = ReadText.Line(text: whole, frame: line.frame)
            done.append(line)
            for index in same.dropFirst().reversed() { corrected.remove(at: index) }
        }
        return corrected
    }

    /// Whether `reading`, in `script`, is to be believed rather than `text`, for which macOS chose a language.
    private static func isBetter(_ reading: String, than text: String, _ script: MixedScript) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        let isLatin: (Unicode.Scalar) -> Bool = { $0.value < 0x370 || (0x1E00...0x1EFF).contains($0.value) }
        let (own, others) = (letters.count(where: script.has), letters.count { !isLatin($0) && !script.has($0) })
        // It recognized another script.
        if others * 2 > letters.count { return false }
        // Where it found the script itself it is right, but for the English among Hindi.
        return script == .hindi || reading.unicodeScalars.count(where: script.has) > own
    }

    /// How many letters stand alone in `text`, those of `script` left out.
    private static func single(_ text: String, _ script: MixedScript) -> Int {
        text.split(separator: " ").count { $0.count == 1 && $0.first?.isLetter == true && !script.owns($0) }
    }

    /// The line that is `reading` when read in `script`, and `english` in English.
    static func merged(_ reading: String, _ script: MixedScript, english: String) -> String {
        let others = english.split(separator: " ").map(String.init)
        let words = joined(reading.split(separator: " ").map(String.init), as: others)
        var whole: [String] = []
        // Between two words that both have, each has its own reading of the same.
        var (start, otherStart) = (0, 0)
        for (index, other) in pairs(words, others) + [(words.count, others.count)] {
            whole += merged(words[start..<index], script, others[otherStart..<other])
            if index < words.count {
                // After a Hindi word it can be the full stop it looks like.
                let isFullStop = words[index] == "।" && index > 0 && script.owns(words[index - 1])
                whole.append(isFullStop ? words[index] : others[other])
            }
            (start, otherStart) = (index + 1, other + 1)
        }
        return whole.joined(separator: " ")
    }

    private static func merged(
        _ words: ArraySlice<String>, _ script: MixedScript, _ others: ArraySlice<String>
    ) -> [String] {
        guard !others.isEmpty else { return Array(words) }
        guard words.contains(where: { script.owns($0) }) else { return Array(others) }
        guard words.count == others.count else { return Array(words) }
        return zip(words, others).map { script.owns($0) ? $0 : $1 }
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
}
