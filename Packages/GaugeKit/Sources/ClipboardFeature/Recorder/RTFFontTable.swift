import Foundation

/// Goes through a font table in RTF, to tell whether it has nothing but the names of fonts.
///
/// AppKit shows other text in one as if it were outside. A word there can be split by commands, so that it isn't
/// found in the source, and is lost once the table is passed over. Whatever isn't written as Word and macOS write
/// their fonts counts as such a text.
struct RTFFontTable {
    /// Commands that say what a font is like, and show nothing.
    private static let words: Set<String> = [
        "f", "fnil", "froman", "fswiss", "fmodern", "fscript", "fdecor", "ftech", "fbidi", "fcharset", "fprq", "fbias",
        "flomajor", "fhimajor", "fdbmajor", "fbimajor", "flominor", "fhiminor", "fdbminor", "fbiminor",
    ]
    /// Groups beside a font's name, which every reader passes over.
    private static let groups: Set<String> = ["panose", "falt", "fname"]

    private let bytes: [UInt8]
    private var place: Int

    /// Whether only fonts come between `place`, right after the table's own command, and the end of its group.
    static func hasOnlyFonts(in bytes: [UInt8], from place: Int) -> Bool {
        var table = RTFFontTable(bytes: bytes, place: place)
        return table.readsFonts()
    }

    private mutating func readsFonts() -> Bool {
        while true {
            skipSpace()
            if takes("}") { return true }
            if takes("{") {
                guard readsFont() else { return false }
                skipSpace()
                guard takes("}") else { return false }
            } else if !readsFont() {
                return false
            }
        }
    }

    /// One font: what it is like, its name and a semicolon.
    private mutating func readsFont() -> Bool {
        var hasNumber = false
        skipSpace()
        while let word = takeWord() {
            guard Self.words.contains(word.name) else { return false }
            if word.name == "f", word.hasNumber { hasNumber = true }
            skipLineEnds()
        }
        return hasNumber && readsName(until: ";", mayHaveGroups: true)
    }

    /// A name, which has no commands but those for single letters.
    private mutating func readsName(until end: Unicode.Scalar, mayHaveGroups: Bool) -> Bool {
        while place < bytes.count {
            if takes(end) { return true }
            if takes("{") {
                guard mayHaveGroups, takes("\\"), takes("*"), let word = takeWord(), Self.groups.contains(word.name),
                    readsName(until: "}", mayHaveGroups: false)
                else { return false }
            } else if takes("\\") {
                // The two digits after it are read as part of the name.
                guard takes("'") else { return false }
            } else if takes("}") {
                return false
            } else {
                place += 1
            }
        }
        return false
    }

    /// The command that comes next, with its number and the space that ends it.
    private mutating func takeWord() -> (name: String, hasNumber: Bool)? {
        guard place + 1 < bytes.count, bytes[place] == UInt8(ascii: "\\"), Self.isLetter(bytes[place + 1]) else {
            return nil
        }
        let name = bytes[(place + 1)...].prefix(while: Self.isLetter)
        let number = bytes[name.endIndex...].prefix { (0x30...0x39).contains($0) }
        place = number.endIndex
        _ = takes(" ")
        return (String(bytes: name, encoding: .ascii) ?? "", !number.isEmpty)
    }

    private mutating func takes(_ character: Unicode.Scalar) -> Bool {
        guard place < bytes.count, bytes[place] == UInt8(ascii: character) else { return false }
        place += 1
        return true
    }

    private mutating func skipLineEnds() { while takes("\r") || takes("\n") {} }
    private mutating func skipSpace() { while takes(" ") || takes("\r") || takes("\n") {} }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }
}
