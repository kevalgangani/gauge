import GaugeUI
import SwiftUI

/// CPU's rows in the group "Contents" of its Dropdown tab.
struct CPUSettingsRows: View {
    @Bindable var preferences: CPUPreferences
    /// Knows whether the Cores section shows, without which its option has nothing to act on.
    let customization: DropdownCustomization?

    var body: some View {
        ProcessOptionsRows(preferences.processes, title: CPUDropdown.processes.title)
        Toggle(isOn: $preferences.groupsCoresByKind) {
            Text("Group cores by type", bundle: .module)
        }
        .disabled(customization?.isShown(CPUDropdown.cores.id) == false)
    }
}
