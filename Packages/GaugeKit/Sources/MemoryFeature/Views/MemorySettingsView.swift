import GaugeUI
import SwiftUI

/// Memory's rows in the Settings page's Options: whether inactive memory counts as free,
/// how many top processes to list, whether by app, and which memory they show.
struct MemorySettingsView: View {
    @Bindable var preferences: MemoryPreferences

    var body: some View {
        Toggle(isOn: $preferences.countsInactiveAsFree) {
            Text("Count inactive memory as free", bundle: .module)
            Text("Used memory leaves out app memory macOS hasn't used recently.", bundle: .module)
        }
        SettingsPicker(selection: $preferences.topProcessCount) {
            ForEach(MemoryPreferences.topProcessCountChoices, id: \.self) { count in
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
        SettingsPicker(selection: $preferences.processMemory) {
            Text("Memory footprint", bundle: .module).tag(ProcessMemory.footprint)
            Text("Real memory", bundle: .module).tag(ProcessMemory.resident)
        } label: {
            Text("App memory", bundle: .module)
        }
        .disabled(preferences.topProcessCount == 0)
    }

    private func choiceLabel(_ count: Int) -> Text {
        count == 0 ? Text("None", bundle: .module) : Text(count, format: .number)
    }
}
