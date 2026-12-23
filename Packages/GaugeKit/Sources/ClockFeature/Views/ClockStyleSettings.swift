import SwiftUI

/// The two choices of looks, shown beside the dropdown's preview.
struct ClockStyleSettings: View {
    @Bindable var preferences: ClockPreferences

    var body: some View {
        Section {
            Picker(selection: $preferences.overviewStyle) {
                Text("Clock Face", bundle: .module).tag(ClockOverviewStyle.face)
                Text("Day Ring", bundle: .module).tag(ClockOverviewStyle.ring)
            } label: {
                Text("Top", bundle: .module)
            }
            .pickerStyle(.segmented)
            Picker(selection: $preferences.cityStyle) {
                Text("Day and Night Bars", bundle: .module).tag(ClockCityStyle.bars)
                Text("Clock Faces", bundle: .module).tag(ClockCityStyle.faces)
            } label: {
                Text("Cities", bundle: .module)
            }
            .pickerStyle(.segmented)
        }
    }
}
