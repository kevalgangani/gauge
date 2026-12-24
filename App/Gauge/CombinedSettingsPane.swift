import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined page: the item as it looks in the menu bar, the readings it shows
/// (``CombinedReadingsSection``), the modules its dropdown stacks, and its shortcut.
struct CombinedSettingsPane: View {
    let model: SettingsModel

    private var combined: CombinedSettingsModel { model.combined }

    var body: some View {
        Form {
            Section {
                strip
            } footer: {
                if let note {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
            }
            CombinedReadingsSection(model: model)
            dropdownSection
            Section {
                ModuleShortcutRow(
                    model: model, title: "Shortcut", detail: "Opens this dropdown from any app.",
                    name: DropdownHotkeys.combinedName)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - The strip

    /// The menu bar as it looks now or, while Combined isn't in it, how the item would look.
    @ViewBuilder private var strip: some View {
        if model.instances.contains(where: { $0.isCombined && $0.isShown }) {
            MenuBarStrip(model: model) { $0.isCombined }
        } else {
            let entries = combined.labelEntries
            MenuBarStripFrame {
                if entries.isEmpty {
                    Text("Add a reading below.").foregroundStyle(.secondary)
                } else {
                    CombinedMenuBarLabel(entries: entries)
                        .modifier(MenuBarStripItem(isHighlighted: true))
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// Why Combined isn't in the menu bar; nil when it is.
    private var note: LocalizedStringResource? {
        if !combined.isEnabled { return "Combined is off. Turn it on in the sidebar to show it in the menu bar." }
        guard combined.isOnWithoutReadings else { return nil }
        return "Combined has no readings to show, so it isn't in the menu bar. Add at least one below."
    }

    // MARK: - The dropdown

    private var dropdownSection: some View {
        Section {
            ReorderableList(
                ids: combined.dropdownRows.map(\.featureID.rawValue), columns: 3, rowHeight: 28,
                onMove: { combined.moveDropdownModule(FeatureID(rawValue: $0), to: $1) },
                canMove: { combined.dropdownIDs.contains(FeatureID(rawValue: $0)) },
                name: { id in feature(id).map { Text(type(of: $0).displayName) } ?? Text(verbatim: "") },
                row: { id in
                    if let feature = feature(id) { dropdownRow(feature) }
                })
        } header: {
            Text("Modules in the dropdown")
        } footer: {
            Text("Drag to change their order.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func feature(_ id: String) -> (any Feature)? {
        combined.dropdownRows.first { $0.featureID.rawValue == id }
    }

    /// How wide macOS 27 draws a mini switch.
    private static let switchWidth: CGFloat = 36

    private func dropdownRow(_ feature: any Feature) -> some View {
        let appearance = SettingsPageAppearance.module(feature)
        let id = feature.featureID
        let isIncluded = Binding(
            get: { combined.dropdownIDs.contains(id) },
            set: { combined.setDropdownIncluded($0, featureID: id) })
        return HStack(spacing: 8) {
            SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
            appearance.title.lineLimit(1).accessibilityHidden(true)
            Spacer(minLength: 8)
            BareSwitch(appearance.title, isOn: isIncluded)
                .controlSize(.mini)
                // Until it is drawn it says it is as wide as a regular one, which would cost a column.
                .frame(idealWidth: Self.switchWidth)
        }
    }
}
