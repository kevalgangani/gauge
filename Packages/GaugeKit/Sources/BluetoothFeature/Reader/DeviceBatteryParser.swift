import Foundation
import SystemKit

/// Turns the Bluetooth report and the accessory readings into device batteries.
///
/// The report names every paired device and says which are connected; AirPods report
/// their levels there. Apple accessories report theirs through the HID driver instead.
/// Only devices in the report's connected list count: macOS keeps the last levels of
/// disconnected AirPods there too.
enum DeviceBatteryParser {
    /// One device of the report.
    private struct ReportDevice {
        let name: String
        let address: String
        let minorType: String?
        let main: Double?
        let left: Double?
        let right: Double?
        let caseLevel: Double?
    }

    /// Connected devices with a usable level, sorted by name. An unreadable or missing
    /// `report` still lists the HID accessories, under the name and kind in `known` (what
    /// earlier reports said, by address), else their driver's name.
    static func devices(
        report: Data?, hid: [HIDAccessoryBattery], known: [String: (name: String, kind: DeviceKind)] = [:]
    ) -> [DeviceBattery] {
        let connected = report.map(connectedDevices) ?? []
        let hidByAddress = Dictionary(hid.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
        var devices = connected.compactMap { device in
            DeviceBattery(
                id: device.address, name: device.name, kind: DeviceKind(minorType: device.minorType),
                main: device.main ?? hidByAddress[device.address].map(fraction),
                left: device.left, right: device.right, caseLevel: device.caseLevel)
        }
        let reported = Set(connected.map(\.address))
        devices += hid.filter { !reported.contains($0.address) }.compactMap { accessory in
            let remembered = known[accessory.address]
            return DeviceBattery(
                id: accessory.address,
                name: remembered?.name ?? (accessory.product.isEmpty ? genericName : accessory.product),
                kind: remembered?.kind ?? .other, main: fraction(accessory))
        }
        return devices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static var genericName: String {
        String(localized: LocalizedStringResource("Bluetooth Device", bundle: .bluetoothFeature))
    }

    private static func fraction(_ accessory: HIDAccessoryBattery) -> Double {
        Double(accessory.percent) / 100
    }

    /// The devices under `device_connected`; empty when the report doesn't parse.
    private static func connectedDevices(_ report: Data) -> [ReportDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
            let sections = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        return sections.flatMap { section -> [ReportDevice] in
            let entries = section["device_connected"] as? [[String: Any]] ?? []
            return entries.flatMap { entry in
                entry.compactMap { name, value in
                    (value as? [String: Any]).flatMap { reportDevice(name: name, fields: $0) }
                }
            }
        }
    }

    private static func reportDevice(name: String, fields: [String: Any]) -> ReportDevice? {
        guard let address = fields["device_address"] as? String else { return nil }
        return ReportDevice(
            name: name, address: AccessoryBatteries.normalizedAddress(address),
            minorType: fields["device_minorType"] as? String,
            main: percent(fields["device_batteryLevelMain"]), left: percent(fields["device_batteryLevelLeft"]),
            right: percent(fields["device_batteryLevelRight"]), caseLevel: percent(fields["device_batteryLevelCase"]))
    }

    /// `"61%"` as 0.61; anything else, or a value outside 0…100 %, as `nil`.
    private static func percent(_ value: Any?) -> Double? {
        guard let text = value as? String, text.hasSuffix("%"),
            let number = Int(text.dropLast().trimmingCharacters(in: .whitespaces)), (0...100).contains(number)
        else { return nil }
        return Double(number) / 100
    }
}
