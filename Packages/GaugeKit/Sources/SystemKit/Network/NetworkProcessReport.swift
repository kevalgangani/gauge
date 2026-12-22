import Foundation

/// Each process's network traffic over one second, as CSV, from `/usr/bin/nettop`.
///
/// `nettop -P -n -L 2 -J bytes_in,bytes_out -x -t external -d -s 1` prints two samples a
/// second apart: per process (`-P`), without looking up host names (`-n`), only bytes in and
/// out (`-J`), as raw numbers (`-x`), for external interfaces only (`-t external`, leaving
/// loopback out), the second sample as the change since the first (`-d`). It needs no
/// privileges and lists every user's processes.
///
/// Purely local: nettop reads the kernel's socket statistics and sends nothing. Without `-n`
/// it asks DNS for the name of every remote address, which can also take seconds.
public enum NetworkProcessReport {
    static let executable = "/usr/bin/nettop"
    static let arguments = ["-P", "-n", "-L", "2", "-J", "bytes_in,bytes_out", "-x", "-t", "external", "-d", "-s", "1"]
    /// The time the second sample covers, in seconds (`-s 1`).
    public static let sampleSeconds = 1.0

    /// Runs nettop, off the caller's actor, with BluetoothReport's runner: it gives up after
    /// `timeout`, asking nettop to stop and killing it a second later if it hasn't.
    /// - Throws: ``SystemKitError/commandFailed(_:)`` if it fails or runs past `timeout`.
    public static func read(timeout: Duration = .seconds(5)) async throws -> Data {
        try await BluetoothReport.run(executable: executable, arguments: arguments, timeout: timeout)
    }
}
