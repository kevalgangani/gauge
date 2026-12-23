import GaugeUI
import SwiftUI

/// The Sensors rows in the Dropdown tab's Contents: a checkbox for each group of temperatures.
struct SensorsSettingsRows: View {
    @Bindable var preferences: SensorsPreferences

    var body: some View {
        // One row of the group, whatever the number of groups.
        VStack(alignment: .leading, spacing: 8) {
            Text("Temperatures to show", bundle: .module)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading, spacing: 8
            ) {
                ForEach(SensorCategory.groupedCases, id: \.self) { category in
                    Toggle(isOn: isShown(category)) {
                        Text(category.displayName)
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
    }

    /// On when `category` is not in ``SensorsPreferences/hiddenGroups``.
    private func isShown(_ category: SensorCategory) -> Binding<Bool> {
        Binding(
            get: { !preferences.hiddenGroups.contains(category) },
            set: { isOn in
                preferences.hiddenGroups =
                    isOn
                    ? preferences.hiddenGroups.subtracting([category]) : preferences.hiddenGroups.union([category])
            })
    }
}
