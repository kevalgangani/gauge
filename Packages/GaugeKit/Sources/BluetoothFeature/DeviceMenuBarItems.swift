import GaugeCore
import GaugeUI
import SwiftUI

/// The menu bar items of Bluetooth devices: one per known device, off until the user turns it
/// on, present while it is connected and drawn as Symbol & Value.
@MainActor
enum DeviceMenuBarItems {
    /// The item id under which the warning every device shares is saved.
    static let warningSettingsID = "battery.devices"

    /// When a device turns red: below 20 % by default, adjustable from 5 % to 50 %. Levels are
    /// rough estimates that can climb a little after a rest, and earbuds report the lower of
    /// two, so the warning ends 5 points above the limit.
    static let warningRule = WarningRule(
        comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
        margin: 0.05)

    /// One item per known device, in name order. With `preferences`' "AirPods as one item"
    /// on, AirPods show their earbuds over their case.
    static func items(
        model: DeviceBatteryModel, settings: SettingsStore, preferences: BluetoothPreferences? = nil
    ) -> [MenuBarItem] {
        settings.knownDevices
            .sorted {
                let order = $0.value.name.localizedStandardCompare($1.value.name)
                return order == .orderedSame ? $0.key < $1.key : order == .orderedAscending
            }
            .map { item(id: $0.key, known: $0.value, model: model, preferences: preferences) }
    }

    private static func item(
        id: String, known: KnownDevice, model: DeviceBatteryModel, preferences: BluetoothPreferences?
    ) -> MenuBarItem {
        let kind = DeviceKind(rawValue: known.kind) ?? .other
        let name = LocalizedStringResource.verbatim(known.name)
        return MenuBarItem(
            id: DeviceBatteryModel.itemID(id), title: name, caption: name,
            symbolName: symbolName(kind: kind, name: known.name), tint: .blue, defaultEnabled: false,
            supportedStyles: [.value], warningRule: warningRule,
            formatThreshold: { Formatters.percent($0) }, warningSettingsID: warningSettingsID,
            isPresent: model.device(id) != nil, isWatched: model.isWatched(id),
            reading: { [weak model, preferences] in
                reading(
                    model?.device(id), kind: kind, name: known.name, airPodsAsOne: preferences?.airPodsAsOneItem == true
                )
            })
    }

    /// The device's level, its symbol, and the level as the warning value. With
    /// `airPodsAsOne`, AirPods whose case level is known show the lower earbud over the case.
    static func reading(
        _ device: DeviceBattery?, kind: DeviceKind, name: String, airPodsAsOne: Bool = false
    ) -> MenuBarReading {
        let symbol = symbolName(kind: kind, name: name)
        let pair = airPodsAsOne ? device.flatMap { airPodsPair($0, budsSymbol: symbol) } : nil
        return MenuBarReading(
            valueText: device.map { Formatters.percent($0.level) }, fraction: device?.level,
            warningValue: device?.level, pair: pair, symbolName: symbol,
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The earbuds (the lower one) over the case, for AirPods whose case level is known.
    static func airPodsPair(_ device: DeviceBattery, budsSymbol: String) -> MenuBarPair? {
        guard let caseLevel = device.caseLevel, let caseSymbol = caseSymbols[budsSymbol] else { return nil }
        return MenuBarPair(
            top: .init(
                symbol: budsSymbol, label: LocalizedStringResource("Earbuds", bundle: .bluetoothFeature),
                valueText: Formatters.percent(device.level), fraction: device.level),
            bottom: .init(
                symbol: caseSymbol, label: LocalizedStringResource("case", bundle: .bluetoothFeature),
                valueText: Formatters.percent(caseLevel), fraction: caseLevel),
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The charging case drawn under each kind of AirPods; only AirPods have one here.
    private static let caseSymbols = [
        "airpodspro": "airpodspro.chargingcase.wireless", "airpods": "airpods.chargingcase.wireless",
    ]

    /// The SF Symbol for a device of `kind` named `name`.
    static func symbolName(kind: DeviceKind, name: String) -> String {
        switch kind {
        case .mouse: "magicmouse"
        case .keyboard: "keyboard"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .headphones where name.localizedCaseInsensitiveContains("AirPods Pro"): "airpodspro"
        case .headphones where name.localizedCaseInsensitiveContains("AirPods"): "airpods"
        case .headphones: "headphones"
        case .other: "battery.100percent"
        }
    }
}
