import GaugeCore
import GaugeUI

/// One row of "Batteries in the Menu Bar": a Bluetooth device.
struct DeviceRowContent: Identifiable, Equatable {
    let id: String
    let name: String
    let symbolName: String
    /// The level; nil while the device is not connected.
    let level: Double?
}

/// Which devices "Batteries in the Menu Bar" lists.
@MainActor
enum DeviceSettingsRows {
    /// Every connected device and every chosen one (named from what was remembered while it is
    /// away), sorted by name so a row never moves when its switch changes.
    static func rows(devices: DeviceBatteryModel, settings: SettingsStore) -> [DeviceRowContent] {
        var rows: [String: DeviceRowContent] = [:]
        let known = settings.knownDevices
        for id in devices.chosenIDs {
            guard let device = known[id] else { continue }
            rows[id] = content(id: id, name: device.name, kind: DeviceKind(rawValue: device.kind) ?? .other, level: nil)
        }
        for device in devices.connected {
            rows[device.id] = content(id: device.id, name: device.name, kind: device.kind, level: device.level)
        }
        return rows.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private static func content(id: String, name: String, kind: DeviceKind, level: Double?) -> DeviceRowContent {
        DeviceRowContent(
            id: id, name: name, symbolName: DeviceMenuBarItems.symbolName(kind: kind, name: name), level: level)
    }
}
