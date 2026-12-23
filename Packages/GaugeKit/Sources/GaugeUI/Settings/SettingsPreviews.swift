import GaugeCore
import SwiftUI

/// Every shared settings row once, in a grouped form as wide as a settings page, for Xcode
/// previews and the render test.
struct SettingsRowsSample: View {
    @State private var isOn = true
    @State private var notifies = false
    @State private var limit = 0.9
    @State private var devices = ["AirPods Pro", "Studio Display", "MacBook Pro Speakers"]
    @State private var processes = ProcessListPreferences(prefix: "preview", defaults: Self.defaults)

    var body: some View {
        Form {
            Section {
                LimitRow(
                    rule: Self.rule, title: Text(verbatim: "Turn red past a limit"), isOn: $isOn, threshold: $limit,
                    notifies: $notifies, format: { Formatters.percent($0) }, onThresholdEnd: {})
                PermissionRow(
                    Text(verbatim: "Notifications are turned off for Gauge."),
                    button: Text(verbatim: "Open System Settings"), action: {})
            } header: {
                Text(verbatim: "CPU load")
            }
            Section {
                LimitRow(
                    rule: Self.rule, title: Text(verbatim: "Turn red past a limit"), isOn: .constant(false),
                    threshold: .constant(0.5), notifies: .constant(false), format: { Formatters.percent($0) },
                    onThresholdEnd: {})
            } header: {
                Text(verbatim: "Everything off")
            }
            Section {
                ReorderableList(
                    ids: devices,
                    onMove: { devices = MenuBarOrder.moving($0, to: $1, in: devices) },
                    onRemove: { id in devices.removeAll { $0 == id } },
                    canRemove: { $0 != "Studio Display" },
                    name: { Text(verbatim: $0) },
                    row: { Text(verbatim: $0) })
                Button {
                    devices.append("Device \(devices.count + 1)")
                } label: {
                    Text(verbatim: "Add Device")
                }
            } header: {
                Text(verbatim: "Order")
            }
            Section {
                ProcessOptionsRows(processes, title: .verbatim("Top processes"))
            } header: {
                Text(verbatim: "Contents")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let rule = WarningRule(
        comparison: .above, range: 0.1...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true)
    /// Its own store, so a preview never writes the app's settings.
    private static let defaults = UserDefaults(suiteName: "gauge.settings-previews") ?? .standard
}

#Preview("Settings rows, light") { SettingsRowsSample().frame(width: 648).preferredColorScheme(.light) }

#Preview("Settings rows, dark") { SettingsRowsSample().frame(width: 648).preferredColorScheme(.dark) }
