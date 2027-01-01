import Foundation

/// Tells by the text of a link whether opening it could do more than show a page: sign in, confirm something, or use
/// up a link that was made for one person.
///
/// Everything is compared sign by sign as a site reads it, never as characters: a mark such as an accent would make
/// one character of itself and the slash before it, and hide the slash.
enum LinkWords {
    private typealias Text = Substring.UnicodeScalarView

    /// Words that stand for doing something, alone or with ``fillers``.
    private static let words = list([
        "2fa", "accept", "activate", "activation", "approve", "auth", "authenticate", "authentication",
        "authorisation", "authorise", "authorization", "authorize", "callback", "cancel", "confirm",
        "confirmation", "delete", "forgot", "invitation", "invitations", "invite", "invites", "join", "login",
        "logoff", "logon", "logout", "magic", "mfa", "oauth", "oauth2", "openid", "optout", "otp", "passwd",
        "password", "passwords", "recover", "recovery", "reset", "revoke", "saml", "saml2", "signin", "signoff",
        "signon", "signout", "sso", "token", "unsubscribe", "verification", "verify",
    ])
    /// Words that are often with them and change nothing.
    private static let fillers = list([
        "account", "accounts", "address", "admin", "app", "by", "change", "code", "connect", "complete",
        "create", "customer", "device", "email", "form", "id", "identity", "link", "lost", "mail", "member",
        "membership", "my", "new", "newsletter", "now", "onetime", "page", "phone", "process", "register",
        "registration", "request", "set", "signup", "step", "subscription", "success", "to", "update", "user",
        "via", "web", "with", "wp", "your",
    ])
    private static let longestWord = 14

    /// Parts of a host's name.
    private static let hostParts: Set<String> = ["accounts", "auth", "login", "oauth", "signin", "sso"]

    /// Words in the names of query items, besides ``words``.
    private static let itemWords: Set<String> = [
        "code", "email", "hash", "hmac", "jwt", "key", "nonce", "otp", "pass", "pin", "pwd", "sess", "sid", "sig",
        "ticket",
    ]
    /// What such a word can also end in, as in `apikey`. `codec` and `keyword` don't.
    private static let itemEnds = ["auth", "code", "key", "otp", "sig"]
    /// What can be anywhere in the name of a query item.
    private static let itemParts = [
        "credential", "passcode", "passwd", "password", "secret", "sessid", "session", "signature", "token",
    ]

    private static func list(_ words: [String]) -> Set<ArraySlice<UInt8>> {
        Set(words.map { ArraySlice($0.utf8) })
    }

    // MARK: Checks

    /// Whether a link to `host`, in small letters, may be opened. `path` and `query` still have their escapes.
    static func allow(host: String, path: String, query: String) -> Bool {
        let labels = host.split(separator: ".").map { $0.filter { $0 != "-" && $0 != "_" } }
        guard !labels.contains(where: hostParts.contains), let path = decoded(path), let query = decoded(query) else {
            return false
        }
        return !split(Text(path.unicodeScalars), at: "/\\").contains(where: isRiskySegment)
            // A value can be an address with a query of its own.
            && !split(Text(query.unicodeScalars), at: "&;?#").contains(where: isRiskyItem)
    }

    /// Whether a part of a path is one of the words, has something like a query item in it, or looks random.
    private static func isRiskySegment(_ segment: Text) -> Bool {
        hasWord(segment) || isRandomSegment(segment)
            || split(segment, at: "&;?#").contains { $0.contains("=") && isRiskyItem($0) }
    }

    private static func isRiskyItem(_ item: Text) -> Bool {
        let parts = item.split(separator: "=", omittingEmptySubsequences: false)
        // All but the last can be a name, as a value can begin with one.
        if parts.prefix(max(parts.count - 1, 1)).contains(where: isRiskyName) { return true }
        if parts.dropFirst().contains(where: isRiskyValue) { return true }
        return item.split(separator: "=", maxSplits: 1).contains { text in
            isRandomValue(text)
                || (text.first == "/" || text.contains(":/".unicodeScalars))
                    && split(text, at: "/\\").contains(where: hasWord)
        }
    }

    private static func isRiskyValue(_ value: Text) -> Bool {
        // Only the whole of a sentence counts, as somebody may search for it.
        value.contains { $0.properties.isWhitespace || $0 == "+" } ? isOnlyWords(letters(value)) : hasWord(value)
    }

    private static func isRiskyName(_ name: Text) -> Bool {
        let whole = letters(name).filter { !$0.isNumber }
        return itemParts.contains { whole.contains($0) } || isOnlyWords(whole)
            || (nameWords(name) + [whole]).contains { word in
                itemEnds.contains { word.hasSuffix($0) }
                    // Also several of them, or the number of one, as in `keys` and `keyid`.
                    || ["", "s", "id"].contains { end in
                        let start = String(word.dropLast(word.hasSuffix(end) ? end.count : 0))
                        return itemWords.contains(start) || words.contains(ArraySlice(start.utf8))
                    }
            }
    }

    // MARK: Words

    /// Whether `text` is one of the words, or has one between dots and the like, as `user.login` and `login:1` do.
    private static func hasWord(_ text: Text) -> Bool {
        split(text, at: ".,:;#?&=").contains { isOnlyWords(letters($0)) }
    }

    /// Whether `text` is made of ``words`` and ``fillers`` alone, with at least one of ``words``.
    private static func isOnlyWords(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard (1...64).contains(bytes.count) else { return false }
        // For each place, whether words end there, and whether one of them was of the first kind.
        var ends: [(any: Bool, listed: Bool)] = Array(repeating: (false, false), count: bytes.count + 1)
        ends[0].any = true
        for start in bytes.indices where ends[start].any {
            for end in (start + 1)...min(start + longestWord, bytes.count) {
                if words.contains(bytes[start..<end]) {
                    ends[end] = (true, true)
                } else if fillers.contains(bytes[start..<end]) {
                    ends[end] = (true, ends[end].listed || ends[start].listed)
                }
            }
        }
        return ends[bytes.count].listed
    }

    /// The letters and digits of `text`, in small letters and without accents, and ordinary ones for those of
    /// another width.
    private static func letters(_ text: Text) -> String {
        var result = String.UnicodeScalarView()
        result.append(contentsOf: plain(text).lowercased().unicodeScalars.filter { isLetter($0) || isNumber($0) })
        return String(result)
    }

    /// The words of a name such as `inviteId`, `OTPValue` or `api_key`, in small letters.
    private static func nameWords(_ name: Text) -> [String] {
        // Marks and what can't be seen don't end a word.
        let scalars = plain(name).unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint && $0.properties.generalCategory != .nonspacingMark
        }.map { $0 }
        var words = [String.UnicodeScalarView()]
        for (index, scalar) in scalars.enumerated() {
            let isNew =
                index > 0 && scalar.properties.isUppercase
                && (scalars[index - 1].properties.isLowercase
                    || index + 1 < scalars.count && scalars[index + 1].properties.isLowercase)
            if isNew || !isLetter(scalar) { words.append(String.UnicodeScalarView()) }
            if isLetter(scalar) { words[words.count - 1].append(scalar) }
        }
        return words.filter { !$0.isEmpty }.map { String($0).lowercased() }
    }

    private static func plain(_ text: Text) -> String {
        String(Substring(text)).decomposedStringWithCompatibilityMapping
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        [.lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter]
            .contains(scalar.properties.generalCategory)
    }

    private static func isNumber(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .decimalNumber
    }

    private static func split(_ text: Text, at separators: String) -> [Text] {
        text.split { separators.unicodeScalars.contains($0) }
    }

    // MARK: Random text

    private enum Sign { case small, capital, digit }

    /// How many letters and digits `text` has, and how often they change from one kind to another.
    private struct Mixture {
        var count = 0
        var changes = 0
        var hasDigit = false

        init(_ text: some Sequence<UInt8>) {
            var last: Sign?
            for byte in text {
                guard LinkPolicy.isLetterOrDigit(byte) else {
                    // Words of a search and parts of an address count by themselves, as their numbers say little.
                    if "+/.:".utf8.contains(byte) { last = nil }
                    continue
                }
                let sign: Sign = LinkPolicy.isDigit(byte) ? .digit : byte < 0x61 ? .capital : .small
                count += 1
                if sign == .digit { hasDigit = true }
                // A capital starts a word.
                if let last, sign != last, !(last == .capital && sign == .small) { changes += 1 }
                last = sign
            }
        }
    }

    /// Whether a word in `value` has 32 letters and digits or more with at least three changes, or a UUID.
    private static func isRandomValue(_ value: Text) -> Bool {
        value.split { $0.properties.isWhitespace }.contains { word in
            let mixture = Mixture(Substring(word).utf8)
            return mixture.count >= 32 && mixture.changes >= 3 || hasUUID(runs(of: word))
        }
    }

    /// The same for a part of a path, which is often a title with numbers in it, or the name of a class. So only the
    /// runs of letters and digits count that are mixed in themselves. There can be several: an identifier in Base64
    /// has hyphens and underscores as well.
    private static func isRandomSegment(_ segment: Text) -> Bool {
        let runs = runs(of: segment)
        let mixed = runs.map { Mixture($0) }.filter { $0.changes >= 2 }
        return mixed.reduce(0) { $0 + $1.count } >= 32 && mixed.reduce(0) { $0 + $1.changes } >= 3
            && mixed.contains(where: \.hasDigit) || hasUUID(runs)
    }

    private static func runs(of text: Text) -> [Substring.UTF8View] {
        Substring(text).utf8.split { !LinkPolicy.isLetterOrDigit($0) }.map { Substring($0).utf8 }
    }

    private static func hasUUID(_ runs: [Substring.UTF8View]) -> Bool {
        let lengths = [8, 4, 4, 4, 12]
        return runs.indices.dropLast(lengths.count - 1).contains { start in
            zip(runs[start...], lengths).allSatisfy { run, length in
                run.count == length && run.allSatisfy { Character(UnicodeScalar($0)).isHexDigit }
            }
        }
    }

    // MARK: Escapes

    /// `text` without escapes, also where they are escaped again; nil if there is no end to them.
    private static func decoded(_ text: String) -> String? {
        var bytes = Array(text.utf8)
        for _ in 0..<5 {
            guard let next = unescaped(bytes) else {
                return String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1)
            }
            bytes = next
        }
        return nil
    }

    /// `bytes` with each escape replaced by its byte, or nil without any.
    private static func unescaped(_ bytes: [UInt8]) -> [UInt8]? {
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
                let high = Character(UnicodeScalar(bytes[index + 1])).hexDigitValue,
                let low = Character(UnicodeScalar(bytes[index + 2])).hexDigitValue
            {
                result.append(UInt8(high * 16 + low))
                index += 3
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return result.count < bytes.count ? result : nil
    }
}
