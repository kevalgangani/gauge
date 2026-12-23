import GaugeCore
import GaugeUI
import SwiftUI

/// Battery's rows in the Settings page's Options: what the menu bar shows, a different look
/// for each power state and the Energy Use tile's rows, on a Mac with a battery, and AirPods
/// as one item.
struct BatteryOptionsView: View {
    @Bindable var preferences: BatteryPreferences
    let settings: SettingsStore
    /// Whether the Mac has a battery, whose item and dropdown all but the last option apply to.
    let hasBattery: Bool

    var body: some View {
        if hasBattery {
            SettingsPicker(selection: $preferences.menuBarValue) {
                Text("Charge", bundle: .module).tag(BatteryMenuBarValue.charge)
                Text("Time Remaining", bundle: .module).tag(BatteryMenuBarValue.timeRemaining)
            } label: {
                Text("Menu bar shows", bundle: .module)
                Text("Without a time estimate, the menu bar shows the charge.", bundle: .module)
            }
            Toggle(isOn: $preferences.looksPerPowerState) {
                Text("Different look per power state", bundle: .module)
                Text("The Battery item takes the style chosen for charging, on battery or charged.", bundle: .module)
            }
            if preferences.looksPerPowerState {
                ForEach(BatteryPowerState.allCases, id: \.self) { state in
                    SettingsPicker(selection: styleBinding(state)) {
                        ForEach(MenuBarStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    } label: {
                        Text(state.title)
                    }
                    .padding(.leading, Self.indent)
                }
            }
            energyOptions
        }
        Toggle(isOn: $preferences.airPodsAsOneItem) {
            Text("AirPods as one item", bundle: .module)
            Text("AirPods show their earbuds and their case on two lines.", bundle: .module)
        }
    }

    /// The Energy Use tile's options, the same two CPU has for Top Processes.
    @ViewBuilder private var energyOptions: some View {
        SettingsPicker(selection: $preferences.topProcessCount) {
            ForEach(BatteryPreferences.topProcessCountChoices, id: \.self) { count in
                (count == 0 ? Text("None", bundle: .module) : Text(count, format: .number)).tag(count)
            }
        } label: {
            Text("Energy use", bundle: .module)
        }
        Toggle(isOn: $preferences.groupsProcesses) {
            Text("Group by app", bundle: .module)
            Text("Lists each app once, with its helpers added in.", bundle: .module)
        }
        .disabled(preferences.topProcessCount == 0)
    }

    /// How far the per-state pickers are indented under their switch.
    private static let indent: CGFloat = 18

    /// The style chosen for `state`; until one is, the Battery item's own style.
    private func styleBinding(_ state: BatteryPowerState) -> Binding<MenuBarStyle> {
        Binding(
            get: {
                preferences.styles[state]
                    ?? settings.style(itemID: DeviceBatteryModel.macBatteryItemID, default: .value)
            },
            set: { preferences.setStyle($0, for: state) })
    }
}

extension BatteryPowerState {
    /// The state's name, for its picker.
    var title: LocalizedStringResource {
        switch self {
        case .charging: LocalizedStringResource("Charging", bundle: .batteryFeature)
        case .onBattery: LocalizedStringResource("On battery", bundle: .batteryFeature)
        case .charged: LocalizedStringResource("Charged", bundle: .batteryFeature)
        }
    }
}
