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
    static func rows(devices: DeviceBatteryModel) -> [DeviceRowContent] {
        let connected = Dictionary(devices.connected.map { ($0.id, $0) }) { first, _ in first }
        return devices.knownByName.compactMap { id, known in
            if let device = connected[id] {
                return content(id: id, name: device.name, kind: device.kind, level: device.level)
            }
            guard devices.isChosen(id) else { return nil }
            return content(id: id, name: known.name, kind: DeviceKind(rawValue: known.kind) ?? .other, level: nil)
        }
    }

    private static func content(id: String, name: String, kind: DeviceKind, level: Double?) -> DeviceRowContent {
        DeviceRowContent(
            id: id, name: name, symbolName: DeviceMenuBarItems.symbolName(kind: kind, name: name), level: level)
    }
}
