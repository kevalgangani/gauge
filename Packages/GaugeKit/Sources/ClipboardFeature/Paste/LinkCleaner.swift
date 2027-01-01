import Foundation

/// Takes the parts out of an address that only tell its site who opened it and from where.
enum LinkCleaner {
    /// The parameters that do nothing else, in small letters, apart from all that start with `utm_`.
    private static let names: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "twclid", "ttclid", "yclid",
    ]

    /// `address` without them. What stays is written as it was, byte for byte.
    static func cleaned(_ address: String) -> String {
        guard let query = query(of: address) else { return address }
        let parts = parts(of: query)
        let kept = parts.filter { !isTracking($0) }
        guard kept.count < parts.count else { return address }
        let rest = address[query.endIndex...]
        // Without a parameter, the question mark goes too.
        guard kept.contains(where: { !$0.isEmpty }) else {
            return String(address[..<address.utf8.index(before: query.startIndex)] + rest)
        }
        return address[..<query.startIndex] + kept.joined(separator: "&") + rest
    }

    /// The parameters of `address` that ``cleaned(_:)`` leaves out, as they are written there.
    static func tracking(in address: String) -> [String] {
        query(of: address).map { parts(of: $0).filter(isTracking).map(String.init) } ?? []
    }

    /// What is between the first question mark and the fragment.
    private static func query(of address: String) -> Substring? {
        // By bytes: a mark over a letter could otherwise hide the sign before it.
        let end = address.utf8.firstIndex(of: UInt8(ascii: "#")) ?? address.endIndex
        guard let mark = address.utf8[..<end].firstIndex(of: UInt8(ascii: "?")) else { return nil }
        return address[address.utf8.index(after: mark)..<end]
    }

    private static func parts(of query: Substring) -> [Substring] {
        query.utf8.split(separator: UInt8(ascii: "&"), omittingEmptySubsequences: false).map { Substring($0) }
    }

    private static func isTracking(_ part: Substring) -> Bool {
        let name = Substring(part.utf8.prefix { $0 != UInt8(ascii: "=") }).lowercased()
        return name.hasPrefix("utm_") || names.contains(name)
    }
}
