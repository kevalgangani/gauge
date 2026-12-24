import GaugeCore
import HotkeyKit
import SwiftUI

/// The Edit Hotkey sheet of a module: record the global shortcut that opens and closes the
/// module's dropdown. The hotkey changes only on Save; Cancel (or closing the sheet any
/// other way) keeps the one before.
struct EditHotkeySheet: View {
    let moduleName: LocalizedStringResource
    let model: HotkeyEditModel
    /// The module name for a hotkey name, to say which module already uses a shortcut.
    let moduleNameForHotkey: (String) -> String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(String(localized: moduleName)) Hotkey")
                    .font(.headline)
                Text("Press this shortcut anywhere to open or close the \(String(localized: moduleName)) dropdown.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                HotkeyRecorder(model: model)
                    .accessibilityLabel(Text("Shortcut"))
                Button("Clear") { model.clear() }
                    .disabled(model.draft == nil)
                    .accessibilityLabel(Text("Clear Shortcut"))
            }
            message
            footer
        }
        .padding(20)
        .frame(width: 400)
        // Closing the sheet without Save keeps the previous hotkey; after Save this does nothing.
        .onDisappear { model.cancel() }
    }

    /// Gauge's own duplicate, in red, or the modifier rule.
    @ViewBuilder private var message: some View {
        if let name = model.conflictingName {
            let owner = moduleNameForHotkey(name) ?? name
            Label(
                "Already used by the \(owner) dropdown. Choose another shortcut.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.callout)
            .foregroundStyle(.red)
        } else {
            Text("Use at least one of ⌘, ⌃ or ⌥ (Shift alone isn't enough), or a function key such as F5.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) {
                model.cancel()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Save") {
                model.save()
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canSave)
        }
    }
}
