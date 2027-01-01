import Darwin
import Foundation
import os

/// Decides which addresses may be asked for a preview: of a link, of each redirect and of each picture.
///
/// Opening a link can use it up, as with those that sign in or set a new password, can tell its site that somebody
/// has it, and can reach into the local network. So whenever this isn't sure, it says no: a missing preview is a
/// small loss.
///
/// What it can't promise:
/// - That no link for one use is ever opened. Some look like any other.
/// - That the site is still at the addresses it was looked up at. A name can lead elsewhere a moment later, when the
///   page is fetched, and with a proxy or a VPN another computer looks it up.
/// - That an IPv6 address isn't turned into a private IPv4 one by a network with a translation prefix of its own.
///
/// It only knows addresses. Whether the item looks secret, or came from an app that is never saved, is for the
/// caller to check.
struct LinkPolicy: Sendable {
    /// The addresses of a host, as text; none if it has none or they aren't known in time. ``HostLookup`` has the
    /// real ones.
    var resolve: @Sendable (String) async -> [String]

    /// The longest address that is looked at, in bytes.
    private static let longest = 8_192

    /// The address to ask for `url`, or nil if it mustn't be asked.
    ///
    /// Only this one is checked, so only this one may be used: it is always https, and has no fragment, which a page
    /// that runs could read.
    func allowed(_ url: URL) async -> URL? {
        guard let (address, host) = Self.checked(url) else { return nil }
        // Last, as looking up a name tells it to others.
        let addresses = await resolve(host)
        return addresses.isEmpty || addresses.contains(where: Self.isPrivate) ? nil : address
    }

    /// What can be told from the text alone.
    private static func checked(_ url: URL) -> (address: URL, host: String)? {
        guard url.absoluteString.utf8.count <= longest, ["http", "https"].contains(url.scheme?.lowercased()),
            url.user() == nil, url.password() == nil, url.port == nil || url.port == 443,
            let host = url.host(percentEncoded: false).flatMap(publicName),
            let path = decoded(url.path(percentEncoded: true)),
            !path.split(whereSeparator: isSlash).contains(where: isRisky),
            let query = decoded(url.query(percentEncoded: true) ?? ""), !hasRiskyItem(query)
        else { return nil }
        let rest = url.path(percentEncoded: true) + (url.query(percentEncoded: true).map { "?" + $0 } ?? "")
        // Nothing may be read in another way than it was checked.
        guard let address = URL(string: "https://" + host + rest), address.host(percentEncoded: true) == host,
            address.user() == nil, address.port == nil, address.absoluteString == "https://" + host + rest
        else { return nil }
        return (address, host)
    }

    // MARK: Hosts

    private static let privateEnds: Set<String> = [
        "arpa", "corp", "home", "internal", "intranet", "lan", "local", "localdomain", "localhost", "onion", "private",
        "test",
    ]

    /// `host` in small letters and without the dot at its end, if it is the name of a site on the internet.
    private static func publicName(_ host: String) -> String? {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard name.utf8.count <= 253, labels.count > 1, let last = labels.last, !privateEnds.contains(String(last)),
            labels.allSatisfy({ (1...63).contains($0.utf8.count) }),
            name.utf8.allSatisfy({
                isLetterOrDigit($0) || [UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "_")].contains($0)
            }),
            // A number at the end makes it an IP address, in whatever spelling.
            last.utf8.first.map(isDigit) == false
        else { return nil }
        return name
    }

    // MARK: Paths and queries

    /// Parts of a path that stand for doing something, without what joins their words.
    private static let pathWords: Set<String> = [
        "2fa", "accept", "acceptinvitation", "acceptinvite", "accountactivation", "activate", "activateaccount",
        "activation", "approve", "auth", "authenticate", "authentication", "authorisation", "authorise",
        "authorization",
        "authorize", "callback", "cancel", "changepassword", "confirm", "confirmation", "confirmemail",
        "confirmsubscription", "delete", "emailconfirmation", "emailverification", "forgotpassword", "invitation",
        "invitations", "invite", "invites", "join", "login", "logoff", "logon", "logout", "lostpassword", "magic",
        "magiclink", "magiclogin", "mfa", "newpassword", "oauth", "oauth2", "onetimelogin", "openid", "openidconnect",
        "optout", "otp", "passwd", "password", "passwordreset", "recover", "recovery", "reset", "resetpassword",
        "revoke",
        "saml", "saml2", "setpassword", "signin", "signoff", "signon", "signout", "sso", "token", "unsubscribe",
        "userlogin", "verification", "verify", "verifyaccount", "verifyemail", "wplogin",
    ]
    /// Words in the names of query items.
    private static let itemWords: Set<String> = [
        "email", "hash", "hmac", "jwt", "nonce", "pass", "pin", "pwd", "sid", "ticket",
    ]
    /// What such a word can also end in, as in `apikey`. `codec` and `keyword` don't.
    private static let itemEnds = ["auth", "code", "key", "otp", "sig"]
    /// What can be anywhere in the name of a query item.
    private static let itemParts = [
        "credential", "passcode", "passwd", "password", "secret", "session", "signature", "token",
    ]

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

    private static func isSlash(_ character: Character) -> Bool { character == "/" || character == "\\" }

    /// Whether a part of a path is one of the words, or has something like a query item in it.
    private static func isRisky(_ segment: Substring) -> Bool {
        let parts = segment.split(separator: ";")
        return isPathWord(segment) || parts.contains { $0.contains("=") && isRiskyItem($0) }
    }

    /// Small letters, and ordinary ones for those of another width.
    private static func simple(_ text: Substring) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
    }

    private static func hasRiskyItem(_ query: String) -> Bool {
        // A value can be an address with a query of its own.
        query.split { "&;?#".contains($0) }.contains(where: isRiskyItem)
    }

    private static func isRiskyItem(_ item: Substring) -> Bool {
        let parts = item.split(separator: "=", maxSplits: 1)
        // All but the last, as a value can begin with a name.
        let names = item.split(separator: "=", omittingEmptySubsequences: false)
        if names.prefix(max(names.count - 1, 1)).contains(where: isRiskyName) || parts.contains(where: isRandom) {
            return true
        }
        guard parts.count == 2, parts[1].hasPrefix("/") || parts[1].contains("://") else { return false }
        return parts[1].split(whereSeparator: isSlash).contains(where: isPathWord)
    }

    /// Whether `segment` is one of the words, whatever joins them and follows them, as in `sign-in.php;x`.
    private static func isPathWord(_ segment: Substring) -> Bool {
        let word = segment.split { ".;".contains($0) }.first ?? ""
        return pathWords.contains(simple(word).filter { $0.isLetter || $0.isNumber })
    }

    private static func isRiskyName(_ name: Substring) -> Bool {
        let name = simple(name)
        return itemParts.contains { name.contains($0) }
            || name.split { !$0.isLetter }.contains { word in
                itemWords.contains(String(word)) || pathWords.contains(String(word))
                    || itemEnds.contains { word.hasSuffix($0) }
            }
    }

    private enum Sign { case small, capital, digit }

    /// Whether a word in `value` has 32 letters and digits or more, and at least three changes from one kind to
    /// another. Words of a search and parts of an address count by themselves, as their numbers say little.
    private static func isRandom(_ value: Substring) -> Bool {
        value.split(whereSeparator: \.isWhitespace).contains { word in
            var (count, changes) = (0, 0)
            var last: Sign?
            for byte in word.utf8 {
                let sign: Sign? =
                    isDigit(byte) ? .digit : !isLetterOrDigit(byte) ? nil : byte < 0x61 ? .capital : .small
                if sign != nil { count += 1 } else if "+/.:".utf8.contains(byte) { last = nil }
                // A capital starts a word.
                if let sign, let last, sign != last, !(last == .capital && sign == .small) { changes += 1 }
                last = sign ?? last
            }
            return count >= 32 && changes >= 3
        }
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }

    /// Only those of ASCII.
    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        isDigit(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }
}

// MARK: Addresses

extension LinkPolicy {
    /// Whether `address` is anything but the ordinary address of one computer on the internet: private, of this Mac,
    /// of a group, kept for examples or later use, or not readable. Numbers and short forms are understood, and an
    /// IPv6 address that stands for an IPv4 one is judged by that.
    static func isPrivate(_ address: String) -> Bool {
        // The functions below stop at a zero, and one ignores what follows a space.
        guard address.utf8.allSatisfy({ isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: ":") })
        else {
            return true
        }
        if address.contains(":") {
            var number = in6_addr()
            guard inet_pton(AF_INET6, address, &number) == 1 else { return true }
            return isPrivate(withUnsafeBytes(of: number) { Array($0) })
        }
        var number = in_addr()
        guard inet_aton(address, &number) == 1 else { return true }
        // Some programs take 010 for ten, others for eight.
        let decimal = address.split(separator: ".").compactMap { UInt32($0) }
        if decimal.count == 4, decimal.allSatisfy({ $0 < 256 }), isPrivate(decimal.reduce(0) { $0 << 8 | $1 }) {
            return true
        }
        return isPrivate(UInt32(bigEndian: number.s_addr))
    }

    /// The first address of each range, and how many of its bits are the same in all of it.
    private static let privateRanges: [(start: UInt32, bits: UInt32)] = [
        (0x0000_0000, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16), (0xAC10_0000, 12),
        // 192.0.0.0, 192.0.2.0, 192.88.99.0, 192.168.0.0, 198.18.0.0, 198.51.100.0 and 203.0.113.0
        (0xC000_0000, 24), (0xC000_0200, 24), (0xC058_6300, 24), (0xC0A8_0000, 16), (0xC612_0000, 15),
        (0xC633_6400, 24),
        (0xCB00_7100, 24),
        // Groups, and all after them.
        (0xE000_0000, 3),
    ]

    private static func isPrivate(_ number: UInt32) -> Bool {
        privateRanges.contains { ($0.start ^ number) >> (32 - $0.bits) == 0 }
    }

    /// The same for the 16 bytes of an IPv6 address.
    private static func isPrivate(_ bytes: [UInt8]) -> Bool {
        func number(at index: Int) -> UInt32 { bytes[index..<(index + 4)].reduce(0) { $0 << 8 | UInt32($1) } }
        let (first, second) = (number(at: 0), number(at: 4))
        // An IPv4 address in the form of IPv6, and one that a network translates.
        if first == 0, second == 0, number(at: 8) == 0xFFFF { return isPrivate(number(at: 12)) }
        if first == 0x0064_FF9B, second == 0, number(at: 8) == 0 { return isPrivate(number(at: 12)) }
        // 6to4 has the IPv4 address in the middle.
        if first >> 16 == 0x2002 { return isPrivate(number(at: 2)) }
        // All others that are in use begin with 2 or 3.
        guard first >> 29 == 1 else { return true }
        // Kept for protocols (2001::/23), for examples (2001:db8::/32 and 3fff::/20), and given back (3ffe::/16).
        if first >> 9 == 0x2001_0000 >> 9 || first == 0x2001_0DB8 || first >> 12 == 0x3FFF_0 || first >> 16 == 0x3FFE {
            return true
        }
        // A tunnel to an IPv4 address inside a network (ISATAP).
        return number(at: 8) & 0xFDFF_FFFF == 0x0000_5EFE
    }
}

// MARK: Looking up names

/// Asks the system for the addresses of a host.
enum HostLookup {
    /// Threads of its own, as a lookup holds one for as long as it takes. More than four wait for each other.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Gauge.HostLookup"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
        return queue
    }()

    /// The addresses of `host`, IPv4 and IPv6, as text. None if there are none, if it takes longer than `limit`, or
    /// if the task is cancelled.
    ///
    /// A lookup can't be stopped. One that is too late goes on by itself, and its answer is dropped.
    static func addresses(
        of host: String, limit: Duration = .seconds(5),
        look: @escaping @Sendable (String) -> [String] = { systemAddresses(of: $0) }
    ) async -> [String] {
        let answer = HostAnswer()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(continuation)
                queue.addOperation { if !answer.isGiven { answer.give(look(host)) } }
                let seconds = limit / .seconds(1)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) { answer.give([]) }
            }
        } onCancel: {
            answer.give([])
        }
    }

    /// Blocks until the system has an answer.
    private static func systemAddresses(of host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var addresses: [String] = []
        var next = list
        while let entry = next?.pointee {
            var text = [UInt8](repeating: 0, count: Int(NI_MAXHOST))
            let failure = text.withUnsafeMutableBytes { buffer in
                getnameinfo(
                    entry.ai_addr, entry.ai_addrlen, buffer.baseAddress?.assumingMemoryBound(to: CChar.self),
                    socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
            }
            // One that can't be read stays in the list, as an empty text, and makes the host refused.
            addresses.append(failure == 0 ? String(bytes: text.prefix { $0 != 0 }, encoding: .utf8) ?? "" : "")
            next = entry.ai_next
        }
        return addresses
    }
}

/// Passes on the first answer, whether it comes before or after somebody waits for it.
private final class HostAnswer: Sendable {
    private struct State {
        var given: [String]?
        var waiting: CheckedContinuation<[String], Never>?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var isGiven: Bool { state.withLock { $0.given != nil } }

    func wait(_ continuation: CheckedContinuation<[String], Never>) {
        let given = state.withLock { state in
            if state.given == nil { state.waiting = continuation }
            return state.given
        }
        if let given { continuation.resume(returning: given) }
    }

    func give(_ addresses: [String]) {
        let waiting = state.withLock { state -> CheckedContinuation<[String], Never>? in
            guard state.given == nil else { return nil }
            state.given = addresses
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: addresses)
    }
}
