import GaugeCore
import GaugeUI
import SwiftUI

/// The one limit every device shares, on the Alerts tab. It belongs to no single item, so the
/// module shows it itself, also before any device is known.
struct DeviceLimitSection: View {
    private let devices: DeviceBatteryModel
    private let settings: SettingsStore
    @State private var isOn: Bool
    @State private var notifies: Bool
    @State private var threshold: Double

    private static let id = DeviceMenuBarItems.warningSettingsID
    private static let rule = DeviceMenuBarItems.warningRule

    init(devices: DeviceBatteryModel, settings: SettingsStore) {
        self.devices = devices
        self.settings = settings
        _isOn = State(initialValue: settings.warningEnabled(itemID: Self.id, default: Self.rule.defaultEnabled))
        _notifies = State(initialValue: settings.alertEnabled(itemID: Self.id))
        _threshold = State(initialValue: settings.warningThreshold(itemID: Self.id, rule: Self.rule))
    }

    var body: some View {
        Section {
            LimitRow(
                rule: Self.rule, title: Text("Turn red below a limit", bundle: .module),
                isOn: saving($isOn) {
                    settings.setWarningEnabled($0, itemID: Self.id)
                    devices.settingsDidChange()
                },
                // Saved at every step; the menu bar follows when the slider is let go.
                threshold: saving($threshold) { settings.setWarningThreshold($0, itemID: Self.id) },
                notifies: saving($notifies) {
                    settings.setAlertEnabled($0, itemID: Self.id)
                    devices.settingsDidChange()
                },
                format: { Formatters.percent($0) }, onThresholdEnd: devices.settingsDidChange)
        } header: {
            Text("Every device", bundle: .module)
        }
    }

    private func saving<Value>(_ value: Binding<Value>, _ save: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(
            get: { value.wrappedValue },
            set: {
                value.wrappedValue = $0
                save($0)
            })
    }
}
