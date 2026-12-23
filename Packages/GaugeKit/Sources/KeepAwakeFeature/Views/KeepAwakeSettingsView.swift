import GaugeUI
import SwiftUI

/// Keep Awake's group on the Options tab of its Settings page: the display and, on a Mac with a
/// battery, when to stop for it and what closing the lid does.
struct KeepAwakeSettingsView: View {
    @Bindable var preferences: KeepAwakePreferences
    let model: KeepAwakeModel

    var body: some View {
        Section {
            Toggle(isOn: $preferences.keepsDisplayOn) {
                Text("Keep the display on too", bundle: .module)
                Text("Otherwise the display turns off as usual while the Mac stays awake.", bundle: .module)
            }
            if model.hasBattery {
                batteryLimit
            }
        } header: {
            Text("While it's on", bundle: .module)
        } footer: {
            if model.hasBattery {
                KeepAwakeText.lidNote
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var batteryLimit: some View {
        SettingsPicker(selection: $preferences.batteryLimit) {
            ForEach(KeepAwakeBatteryLimit.allCases, id: \.self) { limit in
                Text(verbatim: KeepAwakeText.title(limit)).tag(limit)
            }
        } label: {
            Text("Stop when the battery reaches", bundle: .module)
            Text(verbatim: KeepAwakeText.batteryLimitChoices)
        }
    }
}
