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
        "confirmation", "delete", "forgot", "invitation", "invitations", "invite", "invites", "join", "joinchat",
        "login",
        "logoff", "logon", "logout", "magic", "mfa", "oauth", "oauth2", "openid", "optout", "otp", "passwd",
        "password", "passwords", "recover", "recovery", "reset", "revoke", "saml", "saml2", "secret", "sharedinvite",
        "signin", "signoff",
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
    /// With ``fillers``, words that a title can't be made of alone: they ask somebody to do something.
    private static let titleFillers = fillers.union(
        list([
            "a", "and", "back", "claim", "continue", "download", "finish", "for", "free", "get", "gift", "gifts",
            "here",
            "in", "of", "offer", "one", "open", "order", "our", "payment", "please", "prize", "reward", "setting",
            "share",
            "shared", "sign", "start", "the", "this", "time", "up", "view", "welcome",
        ]))
    private static let longestWord = 14

    /// Parts of a host's name.
    private static let hostParts: Set<String> = ["accounts", "auth", "login", "oauth", "signin", "sso"]

    /// Words in the names of query items, besides ``words``, and what is often with them, besides ``fillers``.
    private static let itemWords = words.union(
        list([
            "code", "email", "hash", "hmac", "jwt", "key", "nonce", "otp", "pass", "pin", "pwd", "sess", "sid", "sig",
            "ticket",
        ]))
    private static let itemFillers = fillers.union(
        list(["access", "api", "client", "ids", "private", "public", "s", "value", "values"]))
    /// What a word in a name can also end in, as in `hotkey`. `codec` and `keyword` don't.
    private static let itemEnds = ["auth", "code", "key", "otp", "sig"]
    /// What can be anywhere in the name of a query item.
    private static let itemParts = [
        "credential", "passcode", "passwd", "password", "secret", "sessid", "session", "signature", "token",
    ]

    /// Names of query items with what people type or read, where a word such as `login` does nothing.
    private static let freeNames: Set<String> = [
        "k", "keyword", "q", "query", "s", "search", "search_query", "text", "title",
    ]
    /// What comes before the hash of a version in the address of code.
    private static let hashKinds: Set<String> = ["blame", "blob", "commit", "commits", "raw", "tree"]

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
        let segments = split(Text(path.unicodeScalars), at: "/\\")
        return !segments.indices.contains { index in
            // An owner and a project come before.
            let isHash = index > 2 && hashKinds.contains(small(segments[index - 1])) && isHash(segments[index])
            return !isHash && isRiskySegment(segments[index])
        }
            // A value can be an address with a query of its own.
            && !split(Text(query.unicodeScalars), at: "&;?#").contains {
                isRiskyItem($0, mayBePlaylist: host == "youtu.be" || ("." + host).hasSuffix(".youtube.com"))
            }
    }

    /// Whether a part of a path is one of the words, has something like a query item in it, or looks random.
    private static func isRiskySegment(_ segment: Text) -> Bool {
        // The name of a company, which many write about.
        small(segment) != "auth0" && hasWord(segment) || isRandomSegment(segment) && !hasTitle(segment)
            || split(segment, at: "&;?#").contains { $0.contains("=") && isRiskyItem($0, mayBePlaylist: false) }
    }

    private static func isRiskyItem(_ item: Text, mayBePlaylist: Bool) -> Bool {
        let parts = item.split(separator: "=", omittingEmptySubsequences: false)
        let name = parts.first.map(small) ?? ""
        // All but the last can be a name, as a value can begin with one. `authuser` is the number of an account.
        let names = parts.prefix(max(parts.count - 1, 1)).dropFirst(name == "authuser" ? 1 : 0)
        if names.contains(where: isRiskyName) { return true }
        if parts.dropFirst().contains(where: { isRiskyValue($0, isFree: freeNames.contains(name)) }) { return true }
        let halves = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        // A playlist has a long identifier.
        return halves.prefix(mayBePlaylist && name == "list" ? 1 : 2).contains(where: isRandomValue)
    }

    /// Whether `value` is one of the words, or a path with one. If it `isFree`, only a path counts.
    private static func isRiskyValue(_ value: Text, isFree: Bool) -> Bool {
        guard isFree else {
            return split(value, at: "/\\").contains { $0.contains(where: isBlank) ? isRiskySentence($0) : hasWord($0) }
        }
        // A path ends at a blank, and what is around it is only text.
        return value.split(whereSeparator: isBlank).contains { part in
            let segments = split(part, at: "/\\")
            return (segments.count > 1 || part.contains(":/".unicodeScalars)) && segments.contains(where: hasWord)
        }
    }

    /// Whether several words do something: as a whole, or the first with a part with a digit after it, which can be a
    /// code. Otherwise they are something to read, such as the name of an article.
    private static func isRiskySentence(_ text: Text) -> Bool {
        if isOnlyWords(letters(text)) { return true }
        let parts = text.split(whereSeparator: isBlank)
        guard let first = parts.first, isWordWithNumber(first) else { return false }
        return (alphanumerics(first).dropFirst() + parts.dropFirst().prefix(1).map(letters))
            .contains { $0.contains(where: \.isNumber) }
    }

    private static func isRiskyName(_ name: Text) -> Bool {
        let whole = letters(name)
        // Cut at digits but not at capitals, which can also be inside a word, as in `signIn2`.
        let runs = Text(plain(name).unicodeScalars).split { !isLetter($0) && !isPartOfLetter($0) }.map(letters)
        return itemParts.contains { whole.filter { !$0.isNumber }.contains($0) }
            || ([whole] + alphanumerics(name) + runs + nameWords(name)).contains { word in
                isOnlyWords(word, of: itemWords, with: itemFillers) || itemEnds.contains { word.hasSuffix($0) }
            }
    }

    // MARK: Words

    /// Whether `text` is one of the words, or has one between dots and the like, as `user.login` and `login:1` do.
    private static func hasWord(_ text: Text) -> Bool {
        split(text, at: ".,:;#?&=~!@|").contains { part in
            // In a title with spaces only the first word can be one that does something.
            isOnlyWords(letters(part)) || part.split(whereSeparator: isBlank).first.map(isWordWithNumber) == true
        }
    }

    /// Whether `text` is one of the words, alone or with what it is for, as `verify-123456` and `invite-abc123-x`.
    private static func isWordWithNumber(_ text: Text) -> Bool {
        let parts = alphanumerics(text)
        var start = ""
        for (index, part) in parts.enumerated() {
            let hasNumber = part.contains(where: \.isNumber)
            // The number of a year or of things says something only at the end.
            if hasNumber, part.count >= 6 || parts[index...].allSatisfy({ $0.contains(where: \.isNumber) }),
                isOnlyWords(start)
            {
                return true
            }
            start += part
            if start.utf8.count > longestText { return false }
        }
        return isOnlyWords(start)
    }

    private static let longestText = 64

    /// Whether `text` is made of ``words`` and ``fillers`` alone, with at least one of ``words``.
    /// What follows the last letter may be a number.
    private static func isOnlyWords(_ text: String) -> Bool { isOnlyWords(text, of: words, with: fillers) }

    private static func isOnlyWords(
        _ text: String, of words: Set<ArraySlice<UInt8>>, with fillers: Set<ArraySlice<UInt8>>, needsWord: Bool = true
    ) -> Bool {
        let bytes = Array(text.utf8)
        // Without the number, if there is one.
        let end = (bytes.lastIndex { !LinkPolicy.isDigit($0) } ?? -1) + 1
        guard (1...longestText).contains(end) else { return false }
        // For each place, whether words end there, and whether one of them was of the first kind.
        var ends: [(any: Bool, listed: Bool)] = Array(repeating: (false, false), count: end + 1)
        ends[0].any = true
        for start in 0..<end where ends[start].any {
            for next in (start + 1)...min(start + longestWord, end) {
                if words.contains(bytes[start..<next]) {
                    ends[next] = (true, true)
                } else if fillers.contains(bytes[start..<next]) {
                    ends[next] = (true, ends[next].listed || ends[start].listed)
                }
            }
        }
        return needsWord ? ends[end].listed : ends[end].any
    }

    /// The letters and digits of `text`, in small letters and without accents, and ordinary ones for those of
    /// another width.
    private static func letters(_ text: Text) -> String {
        var result = String.UnicodeScalarView()
        result.append(contentsOf: plain(text).lowercased().unicodeScalars.filter { isLetter($0) || isNumber($0) })
        return String(result)
    }

    /// The same for each run of letters and digits in `text`.
    private static func alphanumerics(_ text: Text) -> [String] {
        text.split { !isLetter($0) && !isNumber($0) && !isPartOfLetter($0) }.map(letters)
    }

    /// The words of a name such as `inviteId`, `OTPValue` or `api_key`, in small letters.
    private static func nameWords(_ name: Text) -> [String] {
        let scalars = plain(name).unicodeScalars.filter { !isPartOfLetter($0) }.map { $0 }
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

    /// The same signs in small letters, for what has only one spelling.
    private static func small(_ text: Text) -> String { String(Substring(text)).lowercased() }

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

    /// Marks and what can't be seen, which don't end a word.
    private static func isPartOfLetter(_ scalar: Unicode.Scalar) -> Bool {
        [.nonspacingMark, .spacingMark, .enclosingMark].contains(scalar.properties.generalCategory)
            || scalar.properties.isDefaultIgnorableCodePoint
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isWhitespace || scalar == "+" }

    private static func split(_ text: Text, at separators: String) -> [Text] {
        text.split { separators.unicodeScalars.contains($0) }
    }
}

// MARK: Random text

extension LinkWords {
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

    /// Whether `segment` has three words or more between hyphens, and is no request to do something. Then it is a
    /// title, and what looks random only tells it from others.
    private static func hasTitle(_ segment: Text) -> Bool {
        let parts = segment.split(separator: "-").filter { part in
            part.allSatisfy { isLetter($0) || isPartOfLetter($0) }
        }
        let words = parts.map(letters)
        guard !words.contains(where: isOnlyWords),
            !zip(words, words.dropFirst()).contains(where: { isOnlyWords($0 + $1) })
        else { return false }
        // Groups of a key are in capitals, or in both.
        let plain = parts.filter { part in !part.dropFirst().contains { $0.properties.isUppercase } }
        // Two letters are a word where each stands for a syllable, but hardly in scripts with capitals.
        let count = plain.count { part in !part.contains { $0.properties.isCased } || part.count(where: isLetter) >= 3 }
        return count >= 3
            && !plain.allSatisfy { isOnlyWords(letters($0), of: Self.words, with: titleFillers, needsWord: false) }
    }

    private static func isHash(_ segment: Text) -> Bool {
        (7...64).contains(segment.count) && segment.allSatisfy { $0.isASCII && $0.properties.isASCIIHexDigit }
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
