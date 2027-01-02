import Darwin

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
