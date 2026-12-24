import GaugeCore
import GaugeUI
import SwiftUI

/// Under the Battery item on the Menu Bar tab: whether it shows the charge or the time left.
struct BatteryItemRows: View {
    @Bindable var preferences: BatteryPreferences

    var body: some View {
        SettingsPicker(selection: $preferences.menuBarValue) {
            Text("Charge", bundle: .module).tag(BatteryMenuBarValue.charge)
            Text("Time Remaining", bundle: .module).tag(BatteryMenuBarValue.timeRemaining)
        } label: {
            Text("Menu bar shows", bundle: .module)
            Text("Without a time estimate, the menu bar shows the charge.", bundle: .module)
        }
    }
}

/// The Options tab: a style of its own for each power state.
struct BatteryStyleSettings: View {
    @Bindable var preferences: BatteryPreferences
    let settings: SettingsStore

    var body: some View {
        Section {
            Toggle(isOn: $preferences.looksPerPowerState) {
                Text("Different style for each power state", bundle: .module)
                Text("The Battery item changes when you plug in or unplug.", bundle: .module)
            }
            if preferences.looksPerPowerState {
                ForEach(BatteryPowerState.allCases, id: \.self) { state in
                    SettingsPicker(selection: styleBinding(state)) {
                        ForEach(MenuBarStyle.standard) { style in
                            Text(style.displayName).tag(style)
                        }
                    } label: {
                        Text(state.title)
                    }
                }
            }
        } header: {
            Text("Style", bundle: .module)
        }
    }

    /// The style chosen for `state`; until one is, the Battery item's own style.
    private func styleBinding(_ state: BatteryPowerState) -> Binding<MenuBarStyle> {
        Binding(
            get: {
                preferences.styles[state]
                    ?? settings.style(itemID: BatteryMonitor.id.rawValue, default: .value)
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
