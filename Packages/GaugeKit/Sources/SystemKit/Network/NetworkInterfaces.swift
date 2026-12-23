// Hand-written over getifaddrs: no maintained Swift library exposes per-interface byte counters.
import Darwin

/// One network interface: its flags, cumulative byte counters and addresses.
public struct InterfaceRecord: Sendable, Equatable {
    /// The BSD name, for example "en0".
    public var name: String
    /// Whether the interface is administratively up (`IFF_UP`).
    public var isUp: Bool
    /// Whether the driver has resources allocated (`IFF_RUNNING`). On macOS this does not
    /// mean a link: idle Thunderbolt and anpi ports report it too.
    public var isRunning: Bool
    /// Whether this is a loopback interface (`IFF_LOOPBACK`).
    public var isLoopback: Bool
    /// Cumulative bytes received; a UInt32 counter that wraps at 2^32 and restarts when
    /// the link reattaches (see ``lastChange``).
    public var bytesIn: UInt32
    /// Cumulative bytes sent; a UInt32 counter that wraps at 2^32 and restarts when
    /// the link reattaches (see ``lastChange``).
    public var bytesOut: UInt32
    /// When the interface last changed state (`if_data.ifi_lastchange`), in microseconds.
    public var lastChange: Int64
    /// The link speed in bits per second (`if_data.ifi_baudrate`), or `nil` when the driver
    /// reports none. The field is 32-bit, so links of 4.3 Gb/s and faster saturate it.
    public var baudRate: UInt64?
    /// Numeric IPv4 addresses, in the order the kernel lists them.
    public var ipv4: [String]
    /// Numeric IPv6 addresses (link-local ones carry a `%` zone suffix).
    public var ipv6: [String]

    /// Creates a record.
    public init(
        name: String, isUp: Bool, isRunning: Bool, isLoopback: Bool, bytesIn: UInt32, bytesOut: UInt32,
        lastChange: Int64, baudRate: UInt64? = nil, ipv4: [String], ipv6: [String]
    ) {
        self.name = name
        self.isUp = isUp
        self.isRunning = isRunning
        self.isLoopback = isLoopback
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
        self.lastChange = lastChange
        self.baudRate = baudRate
        self.ipv4 = ipv4
        self.ipv6 = ipv6
    }
}

/// The machine's network interfaces, read with `getifaddrs`.
///
/// Purely local: addresses are formatted with `NI_NUMERICHOST`, so nothing is looked up.
public enum NetworkInterfaces {
    private static let microsecondsPerSecond: Int64 = 1_000_000

    /// Returns every interface once, in the order the kernel first lists it.
    ///
    /// An interface without an `AF_LINK` entry gets zero counters.
    public static func current() throws -> [InterfaceRecord] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else {
            throw SystemKitError.kernel(operation: "getifaddrs", code: errno)
        }
        defer { freeifaddrs(head) }

        var records: [InterfaceRecord] = []
        var indexByName: [String: Int] = [:]
        var cursor = head
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            if let index = indexByName[name] {
                records[index] = merged(records[index], with: entry.pointee)
            } else {
                indexByName[name] = records.count
                records.append(merged(emptyRecord(named: name), with: entry.pointee))
            }
            cursor = entry.pointee.ifa_next
        }
        return records
    }

    private static func emptyRecord(named name: String) -> InterfaceRecord {
        InterfaceRecord(
            name: name, isUp: false, isRunning: false, isLoopback: false, bytesIn: 0, bytesOut: 0, lastChange: 0,
            ipv4: [], ipv6: [])
    }

    /// `record` updated with what one `getifaddrs` entry adds: flags and counters from
    /// `AF_LINK`, an address from `AF_INET` or `AF_INET6`.
    private static func merged(_ record: InterfaceRecord, with entry: ifaddrs) -> InterfaceRecord {
        guard let address = entry.ifa_addr else { return record }
        var updated = record
        switch Int32(address.pointee.sa_family) {
        case AF_LINK:
            let flags = Int32(bitPattern: entry.ifa_flags)
            updated.isUp = flags & IFF_UP != 0
            updated.isRunning = flags & IFF_RUNNING != 0
            updated.isLoopback = flags & IFF_LOOPBACK != 0
            if let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                updated.bytesIn = data.ifi_ibytes
                updated.bytesOut = data.ifi_obytes
                updated.baudRate = data.ifi_baudrate > 0 ? UInt64(data.ifi_baudrate) : nil
                updated.lastChange =
                    Int64(data.ifi_lastchange.tv_sec) * microsecondsPerSecond + Int64(data.ifi_lastchange.tv_usec)
            }
        case AF_INET:
            if let text = numericHost(address) { updated.ipv4.append(text) }
        case AF_INET6:
            if let text = numericHost(address) { updated.ipv6.append(text) }
        default:
            break
        }
        return updated
    }

    /// The address as numeric text; never a DNS lookup.
    static func numericHost(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(
            address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
        guard result == 0 else { return nil }
        return buffer.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } }
    }
}
