import GaugeUI
import SwiftUI

/// The tabs of a Settings page and the one that is open.
struct SettingsTabs {
    var titles: [(id: AnyHashable, title: LocalizedStringResource)]
    var selection: Binding<AnyHashable>

    init<Tab: Hashable>(_ tabs: [(id: Tab, title: LocalizedStringResource)], selection: Binding<Tab>) {
        titles = tabs.map { (AnyHashable($0.id), $0.title) }
        self.selection = Binding(
            get: { AnyHashable(selection.wrappedValue) },
            set: { if let tab = $0.base as? Tab { selection.wrappedValue = tab } })
    }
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
            ForEach(tabs.titles, id: \.id) { tab in
                Text(tab.title).tag(tab.id)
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
