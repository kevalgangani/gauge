import Darwin
import Foundation

/// What the kernel answers by name (`sysctlbyname`).
enum Sysctl {
    /// A value of fixed size, such as a number.
    ///
    /// - Parameters:
    ///   - name: For example `"hw.logicalcpu"`.
    ///   - initial: A value of the type the kernel answers with. Its size has to be right.
    /// - Throws: ``SystemKitError/kernel(operation:code:)`` with `errno`.
    static func value<Value: BitwiseCopyable>(_ name: String, initial: Value) throws -> Value {
        var value = initial
        var size = MemoryLayout<Value>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            throw SystemKitError.kernel(operation: "sysctl \(name)", code: errno)
        }
        return value
    }

    /// A text, or `nil` when it can't be read.
    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: bytes, encoding: .utf8)
    }
}
