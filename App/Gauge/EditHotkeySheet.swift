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

extension SettingsModel {
    /// A module as the list of hotkeys names it.
    struct HotkeyModule: Identifiable {
        let id: FeatureID
        let name: LocalizedStringResource
    }

    /// The modules with a row in the list of hotkeys: those on this Mac, and those that aren't but
    /// still have one, saved on another Mac or before a module was split. It keeps its keys taken
    /// and may open a related module, so it has to be there to be cleared.
    func modulesWithHotkeyRow(_ hotkeys: DropdownHotkeys) -> [HotkeyModule] {
        features.filter { $0.isAvailable || hotkeys.hotkeys[$0.featureID] != nil }
            .map { HotkeyModule(id: $0.featureID, name: type(of: $0).displayName) }
    }

    /// The name of the module whose dropdown hotkey is called `name`, also of one that isn't on
    /// this Mac, or "Combined" for the Combined dropdown's.
    func moduleName(forHotkey name: String) -> String? {
        if name == DropdownHotkeys.combinedName { return String(localized: "Combined") }
        if let shortcut = features.lazy.flatMap(\.shortcuts).first(where: { $0.id == name }) {
            return String(localized: shortcut.title)
        }
        return features.first { DropdownHotkeys.name(for: $0.featureID) == name }
            .map { String(localized: type(of: $0).displayName) }
    }
}
