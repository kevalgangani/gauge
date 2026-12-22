// Hand-written over Mach and sysctl calls: no maintained Swift library wraps VM statistics.
import Darwin

/// Virtual-memory page counts captured at one instant (`host_statistics64(HOST_VM_INFO64)`).
public struct VMStatistics: Sendable, Equatable {
    /// Bytes per page.
    public let pageSize: UInt64
    /// Pages not in use.
    public let freePages: UInt64
    /// Pages wired down by the kernel; they can't be paged out.
    public let wiredPages: UInt64
    /// Anonymous pages (app memory, including purgeable pages).
    public let internalPages: UInt64
    /// File-backed pages (part of cached files).
    public let externalPages: UInt64
    /// Purgeable pages the system can drop under pressure.
    public let purgeablePages: UInt64
    /// Pages occupied by the compressor.
    public let compressorPages: UInt64
    /// Pages in active use, anonymous and file-backed.
    public let activePages: UInt64
    /// Pages not used recently, anonymous and file-backed; the first to be reclaimed.
    public let inactivePages: UInt64
    /// Cumulative pages read in from disk since boot (`pageins`).
    public let pageins: UInt64
    /// Cumulative file-backed pages written out to disk since boot (`pageouts`). App memory
    /// goes to the swap file instead: ``swapouts``.
    public let pageouts: UInt64
    /// Cumulative compressed pages written to the swap file since boot (`swapouts`).
    public let swapouts: UInt64

    /// Creates a statistics record. The active, inactive and paging counts default to 0.
    public init(
        pageSize: UInt64, freePages: UInt64, wiredPages: UInt64, internalPages: UInt64, externalPages: UInt64,
        purgeablePages: UInt64, compressorPages: UInt64, activePages: UInt64 = 0, inactivePages: UInt64 = 0,
        pageins: UInt64 = 0, pageouts: UInt64 = 0, swapouts: UInt64 = 0
    ) {
        self.pageSize = pageSize
        self.freePages = freePages
        self.wiredPages = wiredPages
        self.internalPages = internalPages
        self.externalPages = externalPages
        self.purgeablePages = purgeablePages
        self.compressorPages = compressorPages
        self.activePages = activePages
        self.inactivePages = inactivePages
        self.pageins = pageins
        self.pageouts = pageouts
        self.swapouts = swapouts
    }
}

/// Swap file usage (`sysctl vm.swapusage`).
public struct SwapUsage: Sendable, Equatable {
    /// Total swap space, in bytes.
    public let totalBytes: UInt64
    /// Swap space in use, in bytes.
    public let usedBytes: UInt64

    /// Creates a swap usage record.
    public init(totalBytes: UInt64, usedBytes: UInt64) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
    }
}

/// Host-wide memory statistics.
public enum HostMemory {
    /// The host port, looked up once: every `mach_host_self()` call adds a send right
    /// that would have to be deallocated, so calling it per tick would leak.
    private static let host = mach_host_self()

    /// `HOST_VM_INFO64_COUNT`, which Swift doesn't import because it's a computed macro.
    private static let vmInfoCount = mach_msg_type_number_t(
        MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

    /// Returns the current page counts via `host_statistics64` and `host_page_size`.
    public static func statistics() throws -> VMStatistics {
        var pageSize: vm_size_t = 0
        let pageResult = host_page_size(host, &pageSize)
        guard pageResult == KERN_SUCCESS else {
            throw SystemKitError.kernel(operation: "host_page_size", code: pageResult)
        }
        var info = vm_statistics64_data_t()
        var count = vmInfoCount
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw SystemKitError.kernel(operation: "host_statistics64", code: result)
        }
        return VMStatistics(
            pageSize: UInt64(pageSize), freePages: UInt64(info.free_count), wiredPages: UInt64(info.wire_count),
            internalPages: UInt64(info.internal_page_count), externalPages: UInt64(info.external_page_count),
            purgeablePages: UInt64(info.purgeable_count), compressorPages: UInt64(info.compressor_page_count),
            activePages: UInt64(info.active_count), inactivePages: UInt64(info.inactive_count),
            pageins: UInt64(info.pageins), pageouts: UInt64(info.pageouts),
            swapouts: UInt64(info.swapouts))
    }

    /// Returns swap usage via `sysctl vm.swapusage`.
    public static func swapUsage() throws -> SwapUsage {
        let usage: xsw_usage = try sysctlValue("vm.swapusage", initial: xsw_usage())
        return SwapUsage(totalBytes: usage.xsu_total, usedBytes: usage.xsu_used)
    }

    /// Returns the kernel's memory pressure level via `sysctl kern.memorystatus_vm_pressure_level`:
    /// 1 normal, 2 warning, 4 critical.
    public static func pressureLevel() throws -> Int32 {
        try sysctlValue("kern.memorystatus_vm_pressure_level", initial: Int32(0))
    }

    /// Reads a fixed-size sysctl value by name; throws `.kernel(operation: "sysctl <name>", code: errno)`.
    private static func sysctlValue<Value: BitwiseCopyable>(_ name: String, initial: Value) throws -> Value {
        var value = initial
        var size = MemoryLayout<Value>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            throw SystemKitError.kernel(operation: "sysctl \(name)", code: errno)
        }
        return value
    }
}
