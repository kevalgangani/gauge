import GaugeUI
import SwiftUI

/// What macOS lets Gauge do for Clipboard, and what doesn't work without it. Nothing is asked for before the user
/// presses a button.
struct PermissionRows: View {
    let tool: Clipboard
    /// Before the first look, and without a history, nothing is said to be missing.
    @State private var access = PasteboardAccess.allowed
    @State private var mayPressKeys = true

    private var isOn: Bool { tool.settings.isEnabled }

    var body: some View {
        Section {
            if tool.pages.hasPastePermission { pasteRow }
            row(isAllowed: mayPressKeys) {
                Button(action: tool.pages.openAccessibility) { Text("Open System Settings", bundle: .module) }
            } label: {
                Text(AccessibilityList.name)
                if mayPressKeys {
                    Text("Needed to paste for you.", bundle: .module)
                } else {
                    Text("Needed to paste for you. Without it, items are only copied.", bundle: .module)
                }
            }
        } header: {
            Text("Permissions", bundle: .module)
        }
        .disabled(!isOn)
        .task {
            // macOS doesn't tell of a change.
            while !Task.isCancelled {
                look()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func look() {
        guard let recorder = tool.recorder else { return }
        access = recorder.currentAccess()
        mayPressKeys = recorder.mac.hasAccessibility()
    }

    private var pasteRow: some View {
        row(isAllowed: access == .allowed) {
            // Until macOS has asked, its list may not have Gauge in it. The sheet has it ask.
            if access == .notAsked, case .needsAccess? = tool.recorder?.status {
                Button {
                    tool.access?.open()
                } label: {
                    Text("Continue", bundle: .module)
                }
            } else {
                Button {
                    tool.access?.openSystemSettings()
                } label: {
                    Text("Open System Settings", bundle: .module)
                }
            }
        } label: {
            Text("Paste from Other Apps", bundle: .module)
            if access == .allowed || !isOn {
                Text("Needed to save what you copy.", bundle: .module)
            } else {
                Text("Not saving yet. Gauge needs this to read what you copy.", bundle: .module)
            }
        }
    }

    private func row(
        isAllowed: Bool, @ViewBuilder button: () -> some View, @ViewBuilder label: () -> some View
    ) -> some View {
        LabeledContent {
            if isAllowed {
                Label {
                    Text("Allowed", bundle: .module).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "checkmark").foregroundStyle(.green)
                }
            } else {
                button()
            }
        } label: {
            label()
        }
    }
}
