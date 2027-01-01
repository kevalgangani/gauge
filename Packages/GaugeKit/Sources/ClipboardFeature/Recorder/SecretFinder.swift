import Foundation

extension CharacterSet {
    /// What may be around a text without being part of it. Some programs copy the zero that ends their texts.
    static let blankOrNUL = whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0"))
}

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
        let text = text.trimmingCharacters(in: .blankOrNUL)
        return isCardNumber(text) || isKey(text) || isWebToken(text) || isRandom(text)
    }

    private static func hasPrivateKey(_ text: String) -> Bool {
        // Nearly every text is done here. Looking at the bytes takes milliseconds even for the longest.
        let bytes = Data(text.utf8)
        // not a text: what the first line of a key says
        if bytes.range(of: Data("PRIVATE KEY".utf8)) != nil,
            text.contains(/-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|---- BEGIN [A-Z0-9 ]*PRIVATE KEY ----/)
        {
            return true
        }
        return bytes.range(of: Data("PuTTY-User-Key-File-".utf8)) != nil
            && text.contains(/PuTTY-User-Key-File-[0-9]+:/)
    }

    /// 13 to 19 digits, in groups or not, whose last one is right by the Luhn formula.
    private static func isCardNumber(_ text: String) -> Bool {
        // Between two digits: up to two spaces or hyphens, also those that keep a line together.
        let number = /[0-9](?:[ \u{A0}\u{2007}\u{202F}\-\u{2011}]{0,2}[0-9]){12,18}/
        guard text.utf8.count <= 130, text.wholeMatch(of: number) != nil else { return false }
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

    /// A JSON Web Token: an object in Base64, and two more parts, or four when it is encrypted. The first of
    /// those four can be empty.
    private static func isWebToken(_ word: String) -> Bool {
        let token = /[\w\-]+(?:\.[\w\-]+|\.[\w\-]*\.[\w\-]+\.[\w\-]+)\.[\w\-]+/.asciiOnlyWordCharacters()
        return word.hasPrefix("eyJ") && word.wholeMatch(of: token) != nil
    }

    /// 12 to 64 characters with both cases and digits, where the kind of character changes once in four or more.
    private static func isRandom(_ word: String) -> Bool {
        // Only ASCII: Japanese and Chinese write whole sentences without a space.
        guard (12...64).contains(word.utf8.count), word.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else {
            return false
        }
        let kinds = word.map(Kind.init)
        guard [.lowercase, .uppercase, .digit].allSatisfy(kinds.contains) else { return false }
        let changes = zip(kinds, kinds.dropFirst()).count { first, second in
            // A capital starts a word.
            first != second && !(first == .uppercase && second == .lowercase)
        }
        return changes * 4 >= kinds.count && !isAddressOrName(word) && !isNumber(word) && !isCode(word)
    }

    private enum Kind {
        case lowercase, uppercase, digit, symbol

        init(_ character: Character) {
            if character.isLowercase {
                self = .lowercase
            } else if character.isUppercase {
                self = .uppercase
            } else {
                self = character.isNumber ? .digit : .symbol
            }
        }
    }

    /// Whether `word` is an address, an email, a path or a file name.
    private static func isAddressOrName(_ word: String) -> Bool {
        word.prefixMatch(of: /(?:https?:\/\/|~?\/|\.\.?\/|[a-z]:[\/\\])/.ignoresCase()) != nil
            || word.wholeMatch(of: /[\w.+\-]+@[\w\-]+\.[\w.]+/) != nil
            || word.wholeMatch(of: /[\w.@\-]+(?:\/[\w.@\-]+)+/) != nil
            || word.wholeMatch(of: /.+\.[A-Za-z0-9]{1,5}/) != nil
    }

    /// Whether `word` is a UUID, a hexadecimal number such as a hash, or the address of a network device.
    private static func isNumber(_ word: String) -> Bool {
        UUID(uuidString: word) != nil
            || word.wholeMatch(of: /(?:0x)?[0-9A-Fa-f]+/) != nil
            || word.wholeMatch(of: /[0-9A-Fa-f]{2}(?:[:\-][0-9A-Fa-f]{2}){5}/) != nil
    }

    /// Whether `word` is names joined by dots or underscores, or has something in it that code has.
    private static func isCode(_ word: String) -> Bool {
        word.wholeMatch(of: /[\w\-]+(?:\.[\w\-]+)+/) != nil
            || word.wholeMatch(of: /[A-Za-z0-9]+(?:_+[A-Za-z0-9]+)+/) != nil
            || word.contains(/::|->|\(\)|\$[0-9]\.|0x[0-9A-Fa-f]|[A-Za-z0-9]{2}\(|[A-Za-z]{3}\.[A-Za-z]{3}/)
    }
}
