import GaugeUI
import SwiftUI

/// CPU's rows in the Settings page's Dropdown group: what the dropdown shows.
struct CPUSettingsView: View {
    @Bindable var preferences: CPUPreferences

    var body: some View {
        Toggle(isOn: $preferences.showCores) {
            Text("Show cores", bundle: .module)
        }
        Toggle(isOn: $preferences.groupsCoresByKind) {
            Text("Group cores as Performance and Efficiency", bundle: .module)
        }
        .disabled(!preferences.showCores)
        SettingsPicker(selection: $preferences.topProcessCount) {
            ForEach(CPUPreferences.topProcessCountChoices, id: \.self) { count in
                choiceLabel(count).tag(count)
            }
        } label: {
            Text("Top processes", bundle: .module)
        }
        Toggle(isOn: $preferences.groupsProcesses) {
            Text("Group by app", bundle: .module)
            Text("Lists each app once, with its helpers added in.", bundle: .module)
        }
        .disabled(preferences.topProcessCount == 0)
    }

    private func choiceLabel(_ count: Int) -> Text {
        count == 0 ? Text("None", bundle: .module) : Text(count, format: .number)
    }
}
