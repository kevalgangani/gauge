import GaugeUI
import SwiftUI

/// Disk's rows in the Settings page's Options: what the menu bar shows, how free space is
/// counted, how activity is shown and which sections the dropdown lists.
struct DiskSettingsView: View {
    @Bindable var preferences: DiskPreferences
    /// Where the sections' shown flags live, shared with Edit Dropdown.
    let customization: DropdownCustomization

    var body: some View {
        SettingsPicker(selection: $preferences.menuBarValue) {
            Text("Used", bundle: .module).tag(DiskMenuBarValue.used)
            Text("Free Space", bundle: .module).tag(DiskMenuBarValue.free)
        } label: {
            Text("Menu bar shows", bundle: .module)
        }
        Toggle(isOn: $preferences.countsPurgeableAsFree) {
            Text("Count purgeable space as free", bundle: .module)
            Text(
                "Space macOS can clear when it's needed, such as caches, counts as free, as in Finder.", bundle: .module
            )
        }
        SettingsPicker(selection: $preferences.activityMode) {
            Text("Total", bundle: .module).tag(DiskActivityMode.total)
            Text("Per disk", bundle: .module).tag(DiskActivityMode.perDisk)
        } label: {
            Text("Activity", bundle: .module)
        }
        Toggle(isOn: customization.shownBinding(DiskDropdown.removableID)) {
            Text("Show removable disks", bundle: .module)
        }
        Toggle(isOn: customization.shownBinding(DiskDropdown.networkID)) {
            Text("Show network disks", bundle: .module)
        }
        Toggle(isOn: customization.shownBinding(DiskDropdown.notMountedID)) {
            Text("Show disks not mounted", bundle: .module)
        }
    }
}
