import GaugeUI
import SwiftUI

/// The rows of Clipboard's General tab below its shortcuts, as sections for the app's form.
struct GeneralTab: View {
    let tool: Clipboard
    @Bindable var settings: ClipboardSettings

    init(tool: Clipboard) {
        self.tool = tool
        settings = tool.settings
    }

    var body: some View {
        if !settings.isEnabled, let summary = tool.summary, summary.hasHistory { KeptHistorySection(summary: summary) }
        opening
        pasting
        HistorySection(settings: settings, summary: tool.summary)
        PermissionRows(tool: tool)
    }

    private var opening: some View {
        Section {
            EdgeRow(tool: tool)
                .task(id: settings.isEnabled) { await tool.summary?.follow() }
            Toggle(isOn: $settings.showsInMenuBar) { Text("Show in menu bar", bundle: .module) }
        }
        .disabled(!settings.isEnabled)
    }

    private var pasting: some View {
        Section {
            Toggle(isOn: $settings.pastes) {
                Text("Paste into the app you're using", bundle: .module)
                Text("When off, choosing an item only copies it.", bundle: .module)
            }
            Toggle(isOn: $settings.plainText) {
                Text("Always paste as plain text", bundle: .module)
                Text("Leaves out fonts, colors and sizes.", bundle: .module)
            }
            SettingsPicker(selection: $settings.separator) {
                Text("A new line", bundle: .module).tag(Separator.newLine)
                Text("A space", bundle: .module).tag(Separator.space)
                Text("A comma", bundle: .module).tag(Separator.comma)
                Text("Nothing", bundle: .module).tag(Separator.nothing)
            } label: {
                Text("Between several items, put", bundle: .module)
            }
            Toggle(isOn: $settings.playsSound) { Text("Play a sound when something is copied", bundle: .module) }
        } header: {
            Text("Copy and Paste", bundle: .module)
        }
        .disabled(!settings.isEnabled)
    }
}

/// Opening at the edge. Where that can't be, the switch is off and says why; the setting stays as it is.
private struct EdgeRow: View {
    let tool: Clipboard

    var body: some View {
        let isPossible = tool.canOpenAtEdge
        Toggle(
            isOn: Binding {
                isPossible && tool.settings.opensAtEdge
            } set: {
                tool.settings.opensAtEdge = $0
            }
        ) {
            Text("Open at the edge of the screen", bundle: .module)
            if isPossible {
                Text(
                    "Hold the pointer at the bottom edge, beside the Dock. A full Dock leaves little of it free.",
                    bundle: .module)
            } else {
                Text("Off while the Dock is hidden at the bottom edge, as the Dock comes out there.", bundle: .module)
            }
        }
        .disabled(!isPossible)
        .onAppear { tool.checkEdge() }
    }
}
