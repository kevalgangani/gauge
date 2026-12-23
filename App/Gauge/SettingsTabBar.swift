import GaugeUI
import SwiftUI

/// The tabs of a Settings page, in the middle of the window's toolbar.
struct SettingsTabBar<Tab: Hashable>: View {
    let tabs: [(id: Tab, title: LocalizedStringResource)]
    @Binding var selection: Tab

    var body: some View {
        Picker(selection: $selection) {
            ForEach(tabs, id: \.id) { tab in
                Text(tab.title).tag(tab.id)
            }
        } label: {
            Text("Tab")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
