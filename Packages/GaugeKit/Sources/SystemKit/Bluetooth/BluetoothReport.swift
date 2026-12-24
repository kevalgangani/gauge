import Foundation

/// The Bluetooth section of System Information, as JSON: every paired device, whether it
/// is connected, its kind, and for AirPods and similar, the battery of each part. It is
/// what `system_profiler SPBluetoothDataType -json` prints, and needs no permission.
public enum BluetoothReport {
    /// Runs the report, off the caller's actor.
    /// - Throws: ``SystemKitError/commandFailed(_:)`` if it fails or runs past `timeout`.
    public static func read(timeout: Duration = .seconds(5)) async throws -> Data {
        try await SystemCommand.run(
            executable: SystemCommand.systemProfiler, arguments: ["SPBluetoothDataType", "-json"], timeout: timeout)
    }

    /// A paired device in the report.
    public struct Device: Sendable, Equatable {
        /// Its name, as its owner set it.
        public let name: String
        /// Its address as ``AccessoryBatteries/normalizedAddress(_:)`` has it, when the report gives one.
        public let address: String?
        /// Whether it is listed as connected. One that has just connected can still be listed as not.
        public let isConnected: Bool
        /// Its kind in macOS's words, such as "Headphones".
        public let minorType: String?
        /// Its charge, 0...1; nil when the report says nothing of it, as of a device in parts.
        public var main: Double?
        /// The charge of the left one of a pair.
        public var left: Double?
        /// The charge of the right one.
        public var right: Double?
        /// The charge of the case they lie in.
        public var caseLevel: Double?
    }

    /// The devices in `report`, the connected ones first; none when it doesn't parse.
    public static func devices(in report: Data) -> [Device] {
        guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
            let sections = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        return [("device_connected", true), ("device_not_connected", false)].flatMap { list, isConnected in
            sections.flatMap { $0[list] as? [[String: Any]] ?? [] }.joined().compactMap { name, value in
                (value as? [String: Any]).map { device(name: name, isConnected: isConnected, fields: $0) }
            }
        }
    }

    private static func device(name: String, isConnected: Bool, fields: [String: Any]) -> Device {
        Device(
            name: name, address: (fields["device_address"] as? String).map(AccessoryBatteries.normalizedAddress),
            isConnected: isConnected, minorType: fields["device_minorType"] as? String,
            main: level(fields["device_batteryLevelMain"]), left: level(fields["device_batteryLevelLeft"]),
            right: level(fields["device_batteryLevelRight"]), caseLevel: level(fields["device_batteryLevelCase"]))
    }

    /// `"61%"` as 0.61, and `"%61"`, as Turkish writes it; anything else, or a value outside 0…100 %,
    /// as `nil`.
    private static func level(_ value: Any?) -> Double? {
        // not a text: what stands around a percentage's digits.
        let sign = CharacterSet(charactersIn: "%").union(.whitespaces)
        guard let text = value as? String, text.contains("%"),
            let number = Int(text.trimmingCharacters(in: sign)), (0...100).contains(number)
        else { return nil }
        return Double(number) / 100
    }
}
