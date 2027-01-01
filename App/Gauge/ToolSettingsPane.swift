import GaugeUI
import SwiftUI

/// The Settings page of a tool: the open tab's rows, and on the first tab the tool's shortcuts above them.
struct ToolSettingsPane: View {
    let model: SettingsModel
    let tool: any SettingsTool
    /// The open tab; the first for one that the tool doesn't have.
    let tabID: String?

    var body: some View {
        let tabs = tool.tabs
        let tab = tabs.first { $0.id == tabID } ?? tabs.first
        Form {
            if tab?.id == tabs.first?.id { shortcuts }
            tab?.content
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var shortcuts: some View {
        let shortcuts = tool.shortcuts
        if !shortcuts.isEmpty {
            Section {
                ForEach(shortcuts) { shortcut in
                    // A single one does what the page is about, and needs no name of its own.
                    if shortcuts.count == 1 {
                        ModuleShortcutRow(
                            model: model, title: "Shortcut", detail: "Works in any app.", name: shortcut.id)
                    } else {
                        ModuleShortcutRow(
                            model: model, title: shortcut.title, detail: shortcut.detail, name: shortcut.id)
                    }
                }
            }
            .disabled(!tool.isEnabled)
        }
    }
}

extension SettingsTool {
    /// The tabs of the tool's page for the toolbar, where `open` is the id of the one that is open; nil for a
    /// page that is all in one.
    func settingsTabs(open: Binding<String?>) -> SettingsTabs? {
        let tabs = tabs
        guard tabs.count > 1 else { return nil }
        return SettingsTabs(
            titles: tabs.map(\.title),
            selection: Binding(
                get: { tabs.firstIndex { $0.id == open.wrappedValue } ?? 0 },
                set: { open.wrappedValue = tabs[$0].id }))
    }
}
