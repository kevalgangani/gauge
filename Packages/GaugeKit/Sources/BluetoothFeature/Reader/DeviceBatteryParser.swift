import Foundation
import SystemKit

/// Turns the Bluetooth report and the accessory readings into device batteries.
///
/// The report names every paired device and says which are connected; AirPods report
/// their levels there. Apple accessories report theirs through the HID driver instead.
/// Only devices in the report's connected list count: macOS keeps the last levels of
/// disconnected AirPods there too.
enum DeviceBatteryParser {
    /// Connected devices with a usable level, sorted by name. An unreadable or missing
    /// `report` still lists the HID accessories, under the name and kind in `known` (what
    /// earlier reports said, by address), else their driver's name.
    static func devices(
        report: Data?, hid: [HIDAccessoryBattery], known: [String: (name: String, kind: DeviceKind)] = [:]
    ) -> [DeviceBattery] {
        let connected = report.map(BluetoothReport.devices)?.filter(\.isConnected) ?? []
        let hidByAddress = Dictionary(hid.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
        var devices = connected.compactMap { device in
            device.address.flatMap { address in
                DeviceBattery(
                    id: address, name: device.name, kind: DeviceKind(minorType: device.minorType),
                    main: device.main ?? hidByAddress[address].map(fraction),
                    left: device.left, right: device.right, caseLevel: device.caseLevel)
            }
        }
        let reported = Set(connected.compactMap(\.address))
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
}
