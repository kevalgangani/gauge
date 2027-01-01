import Foundation

/// Recognises texts that are a secret by their look: card numbers, keys and random passwords.
///
/// When it isn't sure, it says no: an ordinary text that is hidden is in the way at every copy, and password
/// managers mark theirs anyway.
enum SecretFinder {
    /// What keys of well-known services start with.
    private static let keyStarts = [
        "ghp_", "gho_", "github_pat_", "glpat-", "sk-", "sk_live_", "rk_live_", "xoxb-", "xoxp-", "AKIA", "ASIA",
        "AIza", "npm_",
    ]

    /// Whether the whole of `text` looks like a secret, or a private key is anywhere in it.
    static func looksSecret(_ text: String) -> Bool {
        if hasPrivateKey(text) { return true }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return isCardNumber(text) || isKey(text) || isWebToken(text) || isRandom(text)
    }

    private static func hasPrivateKey(_ text: String) -> Bool {
        // Nearly every text is done here. Looking at the bytes takes milliseconds even for the longest.
        // not a text: what the first line of a key says
        guard Data(text.utf8).range(of: Data("PRIVATE KEY".utf8)) != nil else { return false }
        return text.contains(/-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----/)
    }

    /// 13 to 19 digits, in groups or not, whose last one is right by the Luhn formula.
    private static func isCardNumber(_ text: String) -> Bool {
        guard text.utf8.count <= 40, text.wholeMatch(of: /[0-9](?:[ \-]?[0-9]){12,18}/) != nil else { return false }
        let digits = text.compactMap(\.wholeNumberValue)
        let sum = digits.reversed().enumerated().reduce(0) { sum, next in
            let (place, digit) = next
            guard !place.isMultiple(of: 2) else { return sum + digit }
            return sum + (digit > 4 ? 2 * digit - 9 : 2 * digit)
        }
        return sum.isMultiple(of: 10)
    }

    private static func isKey(_ word: String) -> Bool {
        keyStarts.contains { word.hasPrefix($0) } && word.prefix(20).count == 20
            && !word.contains(where: \.isWhitespace)
    }

    /// A JSON Web Token: three parts, the first of which is an object in Base64.
    private static func isWebToken(_ word: String) -> Bool {
        word.hasPrefix("eyJ") && word.wholeMatch(of: /[\w\-]+\.[\w\-]+\.[\w\-]+/.asciiOnlyWordCharacters()) != nil
    }

    /// 12 to 64 characters with both cases and digits, which change places with letters at least three times.
    private static func isRandom(_ word: String) -> Bool {
        // Only ASCII: Japanese and Chinese write whole sentences without a space.
        guard (12...64).contains(word.utf8.count), word.utf8.allSatisfy({ (0x21...0x7E).contains($0) }),
            word.contains(where: \.isLowercase), word.contains(where: \.isUppercase)
        else { return false }
        let areDigits = word.filter { $0.isLetter || $0.isNumber }.map(\.isNumber)
        let changes = zip(areDigits, areDigits.dropFirst()).count { $0 != $1 }
        return changes >= 3 && !isSomethingElse(word) && !isMadeOfWords(word)
    }

    /// Whether `word` is an address, a path, an email, a file name, a UUID, a hash or code.
    private static func isSomethingElse(_ word: String) -> Bool {
        word.contains { $0 == "/" || $0 == "\\" }
            || word.wholeMatch(of: /[^@]+@[^@]+\.[A-Za-z]{2,}/) != nil
            || word.wholeMatch(of: /.+\.(?:[a-z0-9]{2,5}|[A-Z0-9]{2,5})/) != nil
            || word.wholeMatch(of: /(?:0x)?[0-9A-Fa-f]+(?:-[0-9A-Fa-f]+)*/) != nil
            || word.contains(/[A-Za-z](?:[._()]|::|->)[A-Za-z]|\(\)/)
    }

    /// Whether at least three in five letters are in words, which start at capitals and end at anything else than
    /// a letter: `iPhone17ProMax256GB` is i, Phone, Pro, Max and GB. A word has three letters and a vowel.
    private static func isMadeOfWords(_ word: String) -> Bool {
        let inWords = word.matches(of: /[A-Z]+(?![a-z])|[A-Z]?[a-z]+/).map(\.output).filter {
            $0.count >= 3 && $0.contains(/[AEIOUYaeiouy]/)
        }
        return 5 * inWords.reduce(0) { $0 + $1.count } >= 3 * word.count(where: \.isLetter)
    }
}
