import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

/// The Combined page: a live preview of the Combined item, the readings it shows
/// (``CombinedReadingsSection``), the modules its dropdown stacks, and its hotkey.
struct CombinedSettingsPane: View {
    let model: SettingsModel
    @Environment(DropdownHotkeys.self) private var hotkeys
    /// The Edit Hotkey sheet's draft while the sheet is open.
    @State private var hotkeyEdit: HotkeyEditModel?

    private var combined: CombinedSettingsModel { model.combined }

    var body: some View {
        Form {
            Section {
                SettingsPageHeader(appearance: .combined)
            }
            preview
            CombinedReadingsSection(model: model)
            dropdownSection
            hotkeySection
        }
        .formStyle(.grouped)
    }

    // MARK: - Preview

    private var preview: some View {
        Section {
            let entries = combined.labelEntries
            HStack {
                Spacer()
                if entries.isEmpty {
                    Text("Add a reading below.")
                        .foregroundStyle(.secondary)
                } else {
                    CombinedMenuBarLabel(entries: entries)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .menuBarSurface()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Combined"))
                        .accessibilityValue(Text(verbatim: CombinedLayout.accessibilityValue(entries)))
                }
                Spacer()
            }
        } header: {
            Text("Preview")
        } footer: {
            if !combined.isEnabled {
                Text("Combined is off. Turn it on in the sidebar to show it in the menu bar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if combined.isOnWithoutReadings {
                Text("Combined has no readings to show, so it isn't in the menu bar. Add at least one below.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Every reading and module row is the same height, so a drag distance maps to a place.
    static let rowHeight: CGFloat = 36

    /// The `toOffset` a list's move takes for a row dragged from `source` to `index`: past
    /// itself when moving down.
    static func listOffset(from source: Int, to index: Int) -> Int {
        index > source ? index + 1 : index
    }

    // MARK: - In the Dropdown

    private var dropdownSection: some View {
        Section {
            let ids = combined.dropdownRows.map(\.featureID.rawValue)
            DraggableRows(ids: ids, rowHeight: Self.rowHeight) { id in
                if let feature = combined.dropdownRows.first(where: { $0.featureID.rawValue == id }) {
                    HStack(spacing: 8) {
                        dropdownRow(feature)
                        DragHandle()
                    }
                }
            }
            .onMoveRow { id, index in
                guard let source = ids.firstIndex(of: id) else { return }
                combined.moveDropdownRows(fromOffsets: [source], toOffset: Self.listOffset(from: source, to: index))
            }
            .formListRows()
        } header: {
            Text("In the Dropdown")
        } footer: {
            Text("Each module shows its first dropdown section. Click a module's name there for its full dropdown.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func dropdownRow(_ feature: any Feature) -> some View {
        let id = feature.featureID
        let isIncluded = combined.dropdownIDs.contains(id)
        let binding = Binding(get: { isIncluded }, set: { combined.setDropdownIncluded($0, featureID: id) })
        return Toggle(isOn: binding) {
            Label {
                Text(type(of: feature).displayName)
            } icon: {
                GaugeSymbol(type(of: feature).symbolName)
                    .frame(width: 15, height: 15)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .accessibilityActions {
            if isIncluded, let index = combined.dropdownIDs.firstIndex(of: id) {
                if index > 0 {
                    Button("Move Up") { combined.moveDropdownModule(id, by: -1) }
                }
                if index < combined.dropdownIDs.count - 1 {
                    Button("Move Down") { combined.moveDropdownModule(id, by: 1) }
                }
            }
        }
    }

    // MARK: - Hotkey

    private var hotkeySection: some View {
        Section("Hotkey") {
            LabeledContent {
                HStack {
                    Group {
                        if let shortcut = hotkeys.combinedHotkey {
                            Text(verbatim: shortcut.displayText)
                        } else {
                            Text("None")
                        }
                    }
                    .foregroundStyle(.secondary)
                    Button("Edit") { hotkeyEdit = hotkeys.combinedEditModel() }
                        .accessibilityLabel(Text("Edit Combined Hotkey"))
                        .centeredInFormRow()
                }
            } label: {
                Text("Shortcut")
            }
            .accessibilityElement(children: .contain)
        }
        .sheet(item: $hotkeyEdit) { edit in
            EditHotkeySheet(
                moduleName: HotkeysSettingsSection.combinedName, model: edit,
                moduleNameForHotkey: model.moduleName(forHotkey:))
        }
    }
}
