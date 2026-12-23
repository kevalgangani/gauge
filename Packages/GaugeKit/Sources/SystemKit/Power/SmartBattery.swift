import Foundation
import IOKit

/// Battery details from the `AppleSmartBattery` registry entry.
public struct SmartBatteryProperties: Sendable, Equatable {
    /// Charge cycles completed.
    public let cycleCount: Int?
    /// Capacity when new, in mAh.
    public let designCapacity: Int?
    /// Capacity at full charge today, in mAh (what System Settings compares with design capacity).
    public let nominalChargeCapacity: Int?
    /// Battery voltage in millivolts.
    public let voltageMillivolts: Int?
    /// Battery current in milliamps: positive while charging, negative while discharging.
    public let amperageMilliamps: Int?
    /// Battery temperature in degrees Celsius, if the registry reports one.
    public let temperatureCelsius: Double?
    /// What the whole Mac drew, in watts, from the adapter, the battery or both; `nil` when
    /// the registry has no plausible figure. One moment, up to a minute ago:
    /// ``SmartBattery/smcSystemWatts(_:)`` is current.
    public let systemWatts: Double?

    /// Creates a set of properties.
    public init(
        cycleCount: Int?, designCapacity: Int?, nominalChargeCapacity: Int?, voltageMillivolts: Int?,
        amperageMilliamps: Int?, temperatureCelsius: Double?, systemWatts: Double? = nil
    ) {
        self.cycleCount = cycleCount
        self.designCapacity = designCapacity
        self.nominalChargeCapacity = nominalChargeCapacity
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.temperatureCelsius = temperatureCelsius
        self.systemWatts = systemWatts
    }
}

/// Reads the `AppleSmartBattery` IOKit service and the battery's SMC temperature.
public enum SmartBattery {
    static let serviceName = "AppleSmartBattery"
    /// Nested dictionary that holds the capacity figures on Apple Silicon.
    static let batteryDataKey = "BatteryData"
    /// The registry's `Temperature` is in hundredths of a degree Celsius.
    static let temperatureScale = 100.0
    /// The SMC key of the battery temperature sensor.
    static let smcTemperatureKey = "TB0T"
    /// The hottest plausible battery reading, in °C; anything hotter is a sensor fault.
    static let maximumPlausibleCelsius = 100.0
    /// The SMC key of what the whole Mac draws, in watts. Undocumented; see docs/PRIVATE_APIS.md.
    static let smcSystemPowerKey = "PSTR"
    /// Nested dictionary that holds the power readings, and the Mac's own draw in it. Neither
    /// is documented; see docs/PRIVATE_APIS.md.
    static let powerTelemetryKey = "PowerTelemetryData"
    static let systemLoadKey = "SystemLoad"
    /// `SystemLoad` is in milliwatts.
    static let milliwattsPerWatt = 1_000.0
    /// The draws a Mac with a battery can have while it is awake to show one, in watts.
    ///
    /// Below: 0 is what a field nobody filled in reads, and a Mac uses less than half a watt
    /// only while it sleeps. Above: the largest adapter gives 140 W and a full battery holds
    /// about 100 Wh, so even both at once, the battery emptied within the hour, stay well
    /// under 300 W. A negative number, which the registry stores as a huge unsigned one, falls
    /// outside too, as would another unit, should a later macOS use one. The SMC's figure for
    /// the same draw is held to the same limits.
    static let plausibleSystemWatts = 0.5...300.0

    /// Whether `celsius` is a real battery reading: above 0 (an unpopulated sensor reads
    /// exactly 0) and at most ``maximumPlausibleCelsius``.
    static func isPlausible(celsius: Double) -> Bool {
        celsius > 0 && celsius <= maximumPlausibleCelsius
    }

    /// Reads the battery's registry properties.
    /// - Throws: `SystemKitError.serviceNotFound("AppleSmartBattery")` when the Mac has no
    ///   battery, or `SystemKitError.kernel` if its properties can't be read.
    public static func read() throws -> SmartBatteryProperties {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(serviceName))
        guard service != IO_OBJECT_NULL else { throw SystemKitError.serviceNotFound(serviceName) }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
        guard result == KERN_SUCCESS, let dictionary = properties?.takeRetainedValue() as? [String: Any] else {
            throw SystemKitError.kernel(operation: "IORegistryEntryCreateCFProperties", code: result)
        }
        return parse(dictionary)
    }

    /// Extracts the properties, looking each capacity key up at the top level first and
    /// then in the nested `BatteryData` dictionary.
    static func parse(_ properties: [String: Any]) -> SmartBatteryProperties {
        let nested = properties[batteryDataKey] as? [String: Any] ?? [:]
        func number(_ key: String) -> NSNumber? {
            (properties[key] as? NSNumber) ?? (nested[key] as? NSNumber)
        }
        return SmartBatteryProperties(
            cycleCount: number("CycleCount")?.intValue,
            designCapacity: number("DesignCapacity")?.intValue,
            nominalChargeCapacity: number("NominalChargeCapacity")?.intValue,
            voltageMillivolts: number("Voltage")?.intValue,
            // Negative currents arrive as UInt64 two's complement; reinterpreting the bits
            // gives the signed value either way.
            amperageMilliamps: number("Amperage").map { Int(Int64(truncatingIfNeeded: $0.uint64Value)) },
            temperatureCelsius: number("Temperature").map { $0.doubleValue / temperatureScale }
                .flatMap { isPlausible(celsius: $0) ? $0 : nil },
            systemWatts: systemWatts(properties[powerTelemetryKey] as? [String: Any]))
    }

    /// The whole Mac's draw in the battery record's power readings, or `nil` when it is missing
    /// or not in ``plausibleSystemWatts``.
    private static func systemWatts(_ telemetry: [String: Any]?) -> Double? {
        guard let milliwatts = (telemetry?[systemLoadKey] as? NSNumber)?.doubleValue else { return nil }
        let watts = milliwatts / milliwattsPerWatt
        return plausibleSystemWatts.contains(watts) ? watts : nil
    }

    /// The battery temperature from the SMC (key `TB0T`), or `nil` if absent or implausible.
    public static func smcTemperature(_ smc: SMCConnection) -> Double? {
        guard let key = SMCKey(smcTemperatureKey), let celsius = try? smc.read(key).number,
            isPlausible(celsius: celsius)
        else { return nil }
        return celsius
    }

    /// What the whole Mac draws now, in watts, from the SMC (key `PSTR`), or `nil` if absent
    /// or not in ``plausibleSystemWatts``. The SMC measures it anew every second.
    public static func smcSystemWatts(_ smc: SMCConnection) -> Double? {
        SMCKey(smcSystemPowerKey).flatMap { systemWatts(from: try? smc.read($0)) }
    }

    /// The draw in the SMC's `value`, in any number type ``SMCValue`` decodes; `flt ` on the
    /// Mac this was measured on.
    static func systemWatts(from value: SMCValue?) -> Double? {
        value?.number.flatMap { plausibleSystemWatts.contains($0) ? $0 : nil }
    }
}
