import Foundation
import GaugeCore
import SystemKit

/// Where device batteries come from: the accessories' HID driver, read often and cheaply,
/// and the Bluetooth report, which runs a tool and is read less often.
public protocol DeviceBatteryReading: Sendable {
    /// The batteries the HID driver reports for connected accessories.
    func hidBatteries() -> [HIDAccessoryBattery]
    /// The Bluetooth report, or `nil` if it couldn't be read.
    func report() async -> Data?
}

/// Reads from the system.
public struct SystemDeviceBatteryReader: DeviceBatteryReading {
    private static let logger = Log.logger(category: "bluetooth")

    /// Creates the reader.
    public init() {}

    public func hidBatteries() -> [HIDAccessoryBattery] {
        AccessoryBatteries.read()
    }

    public func report() async -> Data? {
        do {
            return try await BluetoothReport.read()
        } catch {
            Self.logger.error("Bluetooth report failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
