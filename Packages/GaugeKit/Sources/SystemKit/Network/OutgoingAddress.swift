import Darwin

/// The address the Mac sends from when it talks to the internet, and the interface it is on.
///
/// Purely local: connecting a UDP socket makes the kernel pick a route and a source address
/// but sends nothing, and the destinations are documentation addresses no machine has.
public struct OutgoingAddress: Sendable, Equatable {
    /// The numeric address, for example "192.168.1.20".
    public let address: String
    /// The BSD name of the interface that has the address, for example "en0"; `nil` if none lists it.
    public let interfaceName: String?

    /// Creates the value; ``ipv4()`` and ``ipv6()`` read the real one.
    public init(address: String, interfaceName: String?) {
        self.address = address
        self.interfaceName = interfaceName
    }

    /// The IPv4 source address, or `nil` without an IPv4 route.
    public static func ipv4() -> OutgoingAddress? { towards("192.0.2.1") }

    /// The IPv6 source address (the temporary one, when the Mac uses those), or `nil` without
    /// an IPv6 route.
    public static func ipv6() -> OutgoingAddress? { towards("2001:db8::1") }

    /// The discard port. Never sent to, but connecting needs a port.
    private static let port = "9"

    private static func towards(_ destination: String) -> OutgoingAddress? {
        guard let address = sourceAddress(towards: destination) else { return nil }
        let owner = (try? NetworkInterfaces.current())?.first { record in
            record.ipv4.contains(address) || record.ipv6.contains(address)
        }
        return OutgoingAddress(address: address, interfaceName: owner?.name)
    }

    /// The source address the kernel picks for `destination`, a numeric address.
    private static func sourceAddress(towards destination: String) -> String? {
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
        hints.ai_socktype = SOCK_DGRAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(destination, port, &hints, &list) == 0, let target = list?.pointee else { return nil }
        defer { freeaddrinfo(list) }

        let descriptor = socket(target.ai_family, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        guard connect(descriptor, target.ai_addr, target.ai_addrlen) == 0 else { return nil }

        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        return withUnsafeMutablePointer(to: &storage) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                guard getsockname(descriptor, address, &length) == 0 else { return nil }
                return NetworkInterfaces.numericHost(address)
            }
        }
    }
}
