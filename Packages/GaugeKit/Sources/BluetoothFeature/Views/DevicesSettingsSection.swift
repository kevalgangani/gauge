import GaugeCore
import GaugeUI
import SwiftUI

/// "Batteries in the Menu Bar": every connected Bluetooth device and every chosen one, each
/// with a switch that shows it in the menu bar.
struct DevicesSettingsSection: View {
    let devices: DeviceBatteryModel
    let settings: SettingsStore

    var body: some View {
        Section {
            let rows = DeviceSettingsRows.rows(devices: devices, settings: settings)
            if rows.isEmpty {
                Text(
                    LocalizedStringResource(
                        "Connected Bluetooth devices that report a battery appear here.", bundle: .bluetoothFeature)
                )
                .foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                DeviceSwitchRow(row: row, isOn: chosenBinding(row.id))
            }
        } header: {
            Text(LocalizedStringResource("Batteries in the Menu Bar", bundle: .bluetoothFeature))
        } footer: {
            Text(LocalizedStringResource("Turn a battery on to show it in the menu bar.", bundle: .bluetoothFeature))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        // Devices are read while the page is open: levels every 2 s, the Bluetooth report
        // when the page opens and then at most every 30 s.
        .task {
            var forceReport = true
            while !Task.isCancelled {
                await devices.refresh(forceReport: forceReport)
                forceReport = false
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func chosenBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { devices.isChosen(id) }, set: { devices.setChosen($0, id) })
    }
}

/// A device's icon and name, its level or "Not Connected", and its switch.
private struct DeviceSwitchRow: View {
    let row: DeviceRowContent
    let isOn: Binding<Bool>

    var body: some View {
        let isConnected = row.level != nil
        Toggle(isOn: isOn) {
            HStack(spacing: 8) {
                SidebarIcon(symbolName: row.symbolName, tint: .blue)
                    .saturation(isConnected ? 1 : 0)
                    .opacity(isConnected ? 1 : 0.6)
                Text(verbatim: row.name)
                    .lineLimit(1)
                    .foregroundStyle(isConnected ? .primary : .secondary)
                Spacer()
                if let level = row.level {
                    Text(verbatim: Formatters.percent(level)).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text(LocalizedStringResource("Not Connected", bundle: .bluetoothFeature)).foregroundStyle(
                        .secondary)
                }
            }
        }
    }
}

/// "Highlight in red below" for every device, with its switch and threshold slider, and
/// "Notify Me" for the same limit.
struct DeviceWarningRow: View {
    let devices: DeviceBatteryModel
    let settings: SettingsStore

    @State private var isOn = false
    @State private var notifies = false
    @State private var threshold = DeviceMenuBarItems.warningRule.defaultThreshold

    private static let id = DeviceMenuBarItems.warningSettingsID
    private static let rule = DeviceMenuBarItems.warningRule

    var body: some View {
        let title = Text(LocalizedStringResource("Highlight in red below", bundle: .bluetoothFeature))
        let value = Formatters.percent(threshold)
        LabeledContent {
            HStack(spacing: 10) {
                Slider(
                    value: $threshold, in: Self.rule.range, step: Self.rule.step, label: { title },
                    onEditingChanged: thresholdEditingChanged
                )
                .labelsHidden()
                .accessibilityValue(Text(verbatim: value))
                Text(verbatim: value)
                    .monospacedDigit()
                    .frame(minWidth: 44, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .disabled(!isOn && !notifies)
        } label: {
            HStack(spacing: 10) {
                Toggle(isOn: $isOn) { title }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .fixedSize()
                title.accessibilityHidden(true)
            }
        }
        .onAppear {
            isOn = settings.warningEnabled(itemID: Self.id, default: Self.rule.defaultEnabled)
            notifies = settings.alertEnabled(itemID: Self.id)
            threshold = settings.warningThreshold(itemID: Self.id, rule: Self.rule)
        }
        .onChange(of: isOn) { _, newValue in
            guard newValue != settings.warningEnabled(itemID: Self.id, default: Self.rule.defaultEnabled) else {
                return
            }
            settings.setWarningEnabled(newValue, itemID: Self.id)
            devices.settingsDidChange()
        }
        NotifyMeRow(isOn: notifiesBinding, hasLimit: true)
    }

    private var notifiesBinding: Binding<Bool> {
        Binding(
            get: { notifies },
            set: { newValue in
                notifies = newValue
                settings.setAlertEnabled(newValue, itemID: Self.id)
                devices.settingsDidChange()
            })
    }

    /// Saves the threshold and redraws the menu bar when the slider is let go.
    private func thresholdEditingChanged(_ isEditing: Bool) {
        guard !isEditing else { return }
        settings.setWarningThreshold(threshold, itemID: Self.id)
        devices.settingsDidChange()
    }
}
