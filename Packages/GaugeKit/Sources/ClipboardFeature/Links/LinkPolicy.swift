import Foundation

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
/// - That a public address is outside the person's own network. A router or a server at home or at work can have one,
///   and with IPv6 every device can.
/// - That an IPv6 address isn't turned into a private IPv4 one by a network with a translation prefix of its own.
///
/// It only knows addresses. Whether the item looks secret, or came from an app that is never saved, is for the
/// caller to check.
struct LinkPolicy: Sendable {
    /// What becomes of an address.
    enum Answer: Equatable, Sendable {
        /// This address may be asked, and only this one: it is always https, and has no fragment, which a page that
        /// runs could read.
        case allowed(URL)
        /// It mustn't be asked, now or later.
        case refused
        /// Nobody knows where its host is, as without a network or when too many lookups hang. It mustn't be asked
        /// now; checking it again later can have another answer.
        case unresolved
    }

    /// The addresses of a host, as text; none if it has none or they aren't known in time. ``HostLookup`` has the
    /// real ones.
    var resolve: @Sendable (String) async -> [String]

    /// The longest address that is looked at, in bytes.
    private static let longest = 8_192

    /// Checks a link, or where it is redirected to.
    func allowed(_ url: URL) async -> Answer {
        guard let site = Self.site(of: url),
            LinkWords.allow(host: site.host, path: site.path, query: site.query)
        else { return .refused }
        return await answer(for: site)
    }

    /// Checks where a page says that one of its pictures is. Anyone who sees the page gets that address, and it is
    /// often signed, so its path and query don't matter.
    func allowedPicture(_ url: URL) async -> Answer {
        guard let site = Self.site(of: url) else { return .refused }
        return await answer(for: site)
    }

    /// Comes last, as looking up a name tells it to others.
    private func answer(for site: Site) async -> Answer {
        let addresses = await resolve(site.host)
        if addresses.isEmpty { return .unresolved }
        return addresses.contains(where: Self.isPrivate) ? .refused : .allowed(site.address)
    }

    // MARK: Hosts

    /// An address whose scheme, port and host are fine as far as the text tells.
    private struct Site {
        var address: URL
        var host: String
        var path: String
        var query: String
    }

    private static func site(of url: URL) -> Site? {
        guard url.absoluteString.utf8.count <= longest, ["http", "https"].contains(url.scheme?.lowercased()),
            url.user() == nil, url.password() == nil, hasUsualPort(url),
            let host = url.host(percentEncoded: false).flatMap(publicName)
        else { return nil }
        let (path, query) = (url.path(percentEncoded: true), url.query(percentEncoded: true))
        let text = "https://" + host + path + (query.map { "?" + $0 } ?? "")
        // Nothing may be read in another way than it was checked.
        guard let address = URL(string: text), address.host(percentEncoded: true) == host, address.user() == nil,
            address.port == nil, address.absoluteString == text
        else { return nil }
        return Site(address: address, host: host, path: path, query: query ?? "")
    }

    /// Looks at the text, as a port that is too large to be a number is given as none.
    private static func hasUsualPort(_ url: URL) -> Bool {
        let parts = url.absoluteString.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count > 2, let site = parts[2].split(whereSeparator: { "/?#".contains($0) }).first else {
            return false
        }
        let port = site.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first ?? ""
        return port.isEmpty || port == "443"
    }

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
            name.utf8.allSatisfy({ isLetterOrDigit($0) || ".-_".utf8.contains($0) }),
            // A number at the end makes it an IP address, in whatever spelling.
            last.utf8.first.map(isDigit) == false
        else { return nil }
        return name
    }

    // MARK: Bytes

    static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }

    /// Only those of ASCII.
    static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        isDigit(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }
}
