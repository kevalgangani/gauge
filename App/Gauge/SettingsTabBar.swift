import GaugeUI
import SwiftUI

/// The tabs of a Settings page and the place of the one that is open.
struct SettingsTabs {
    let titles: [LocalizedStringResource]
    let selection: Binding<Int>
}

/// The tabs of a Settings page, in the middle of the window's toolbar.
///
/// There is one bar for all pages, and on a page without tabs it can't be seen or used. macOS draws the
/// mark of the open tab deformed at first in a bar that has just been made.
struct SettingsTabBar: View {
    let tabs: SettingsTabs
    let isShown: Bool

    var body: some View {
        Picker(selection: tabs.selection) {
            ForEach(tabs.titles.indices, id: \.self) { index in
                Text(tabs.titles[index]).tag(index)
            }
        } label: {
            Text("Tab")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .modifier(ToolbarGlass(isShown: isShown))
        .opacity(isShown ? 1 : 0)
        .disabled(!isShown)
        .accessibilityHidden(!isShown)
    }
}

/// The glass macOS puts behind an item of a toolbar, where it does.
private struct ToolbarGlass: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(isShown ? .regular : .identity, in: .capsule)
        } else {
            content
        }
    }
}
