import GaugeUI
import SwiftUI

/// The options that hold for every disk, under the Disk item and each volume's: what the disks
/// show in the menu bar and how free space is counted.
struct DiskItemOptions: View {
    @Bindable var preferences: DiskPreferences
    let model: DiskModel

    var body: some View {
        Picker(selection: $preferences.menuBarValue) {
            Text("Used", bundle: .module).tag(DiskMenuBarValue.used)
            Text("Free Space", bundle: .module).tag(DiskMenuBarValue.free)
        } label: {
            Text("Disks show", bundle: .module)
        }
        .pickerStyle(.segmented)
        // The feature may not be running: the volumes offered under Add Item are read here.
        .task { await model.refreshVolumeList() }
        Toggle(isOn: $preferences.countsPurgeableAsFree) {
            Text("Count purgeable space as free", bundle: .module)
        }
        .help(
            Text(
                "Space macOS can clear when it's needed, such as caches, counts as free, as in Finder.", bundle: .module
            ))
    }
}

/// How the dropdown shows activity, among its contents.
struct DiskActivityOptions: View {
    @Bindable var preferences: DiskPreferences

    var body: some View {
        Picker(selection: $preferences.activityMode) {
            Text("Total", bundle: .module).tag(DiskActivityMode.total)
            Text("Per Disk", bundle: .module).tag(DiskActivityMode.perDisk)
        } label: {
            Text("Activity", bundle: .module)
        }
        .pickerStyle(.segmented)
    }
}
