import GaugeUI
import SwiftUI

/// Keep Awake's options: the display and, on a Mac with a battery, when to stop for it.
struct KeepAwakeSettingsView: View {
    @Bindable var preferences: KeepAwakePreferences
    let model: KeepAwakeModel

    var body: some View {
        Toggle(isOn: $preferences.keepsDisplayOn) {
            Text("Keep the display on too", bundle: .module)
            Text("Otherwise the display turns off as usual while the Mac stays awake.", bundle: .module)
        }
        if model.hasBattery {
            SettingsPicker(selection: $preferences.batteryLimit) {
                ForEach(KeepAwakeBatteryLimit.allCases, id: \.self) { limit in
                    Text(verbatim: KeepAwakeText.title(limit)).tag(limit)
                }
            } label: {
                Text("Stop when the battery reaches", bundle: .module)
            }
        }
    }
}
