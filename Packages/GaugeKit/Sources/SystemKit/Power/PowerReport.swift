import Foundation

/// The Power section of System Information, read for the one figure no public API gives:
/// the battery's maximum capacity as macOS shows it. It is what
/// `system_profiler SPPowerDataType -json` prints, and needs no permission.
public enum PowerReport {
    static let arguments = ["SPPowerDataType", "-json"]
    static let sectionKey = "SPPowerDataType"
    static let healthKey = "sppower_battery_health_info"
    static let maximumCapacityKey = "sppower_battery_health_maximum_capacity"

    /// The battery's maximum capacity as a 0...1 fraction, or `nil` when the report has none.
    /// Runs the report (about 0.15 s) off the caller's actor.
    /// - Throws: ``SystemKitError/commandFailed(_:)`` if it fails or runs past `timeout`.
    public static func maximumCapacity(timeout: Duration = .seconds(5)) async throws -> Double? {
        maximumCapacity(
            in: try await BluetoothReport.run(
                executable: BluetoothReport.executable, arguments: arguments, timeout: timeout))
    }

    /// The maximum capacity in a report, such as 0.89 for `"89%"`. Only the digits are read,
    /// in any script, so it doesn't matter how the language writes a percentage. `nil` when
    /// the figure is missing or isn't within 1...100.
    static func maximumCapacity(in report: Data) -> Double? {
        guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
            let sections = root[sectionKey] as? [[String: Any]],
            let health = sections.lazy.compactMap({ $0[healthKey] as? [String: Any] }).first,
            let text = health[maximumCapacityKey] as? String
        else { return nil }
        let digits = text.compactMap(\.wholeNumberValue)
        guard (1...3).contains(digits.count) else { return nil }
        let percent = digits.reduce(0) { $0 * 10 + $1 }
        return (1...100).contains(percent) ? Double(percent) / 100 : nil
    }
}
