import GaugeCore
import GaugeUI
import SwiftUI

/// Every menu bar item and gap in menu bar order, left to right reading top to bottom. Items of a
/// module that is off stay in the list, dimmed, so they keep a place for when it is turned on. Gaps
/// can be added here, and anything but a device and Combined removed.
///
/// A gap is a "spacer" in the code and in the settings, as in earlier versions.
struct MenuBarOrderSection: View {
    let model: SettingsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            ReorderableList(
                ids: model.instances.map(\.id), rowHeight: Self.rowHeight, onMove: { model.moveItem($0, to: $1) },
                onRemove: { id in withAnimation(change) { model.removeInstance(id) } },
                canRemove: { model.instance(id: $0).map(Self.isRemovable) ?? false },
                name: name, row: row)
            LabeledContent("Blank gap between items") {
                Button("Add Gap") { withAnimation(change) { _ = model.addSpacer() } }
                    .centeredInFormRow()
            }
        } header: {
            Text("Menu bar order")
        } footer: {
            Text("Drag an item to move it. Items of a module that is off are dimmed and keep their place.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private static let rowHeight: CGFloat = 36

    private var change: Animation? { .listChange(reduceMotion: reduceMotion) }

    /// Gaps and items can be removed here; devices are switched off on their page, and Combined in
    /// the sidebar.
    private static func isRemovable(_ instance: MenuBarInstance) -> Bool {
        !instance.isCombined && (instance.item?.hasSettingsPage ?? true)
    }

    @ViewBuilder private func row(_ id: String) -> some View {
        if let instance = model.instance(id: id) {
            MenuBarOrderRow(
                instance: instance, style: styleName(of: instance),
                isModuleOn: instance.feature.map { model.isModuleEnabled($0.featureID) } ?? true,
                spacerWidth: Binding(
                    get: { model.spacerWidth(id: id) }, set: { model.setSpacerWidth($0, id: id) }))
        }
    }

    /// The style, where the user chooses one: two items of a module can differ in nothing else.
    private func styleName(of instance: MenuBarInstance) -> LocalizedStringResource? {
        guard instance.item?.hasSettingsPage == true else { return nil }
        return model.options(instanceID: instance.id)?.style.displayName
    }

    /// "CPU, Graph" for VoiceOver.
    private func name(_ id: String) -> Text {
        guard let instance = model.instance(id: id) else { return Text(verbatim: "") }
        let title = MenuBarOrderRow.title(of: instance)
        return styleName(of: instance).map { Text("\(title), \(Text($0))") } ?? title
    }
}

/// One row of the menu bar order: the item's icon, name and style, dimmed while its module is off, or
/// a gap and its width.
private struct MenuBarOrderRow: View {
    let instance: MenuBarInstance
    let style: LocalizedStringResource?
    let isModuleOn: Bool
    @Binding var spacerWidth: MenuBarSpacerWidth

    var body: some View {
        let isPresent = instance.item?.isPresent ?? true
        // A chosen device that isn't connected is dimmed like an item that is off.
        let isActive = isModuleOn && isPresent
        HStack(spacing: 8) {
            Group {
                icon
                    .saturation(isActive ? 1 : 0)
                Self.title(of: instance)
                    .foregroundStyle(isActive ? .primary : .secondary)
                if let style {
                    Text(style)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            // The row's name says it.
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            if instance.isSpacer {
                widthPicker
            } else if !isPresent {
                Text("Not Connected")
                    .foregroundStyle(.secondary)
            } else if !isModuleOn {
                Text("Off")
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(isActive ? 1 : Self.offOpacity)
    }

    private var widthPicker: some View {
        Picker("Width", selection: $spacerWidth) {
            Text("Narrow").tag(MenuBarSpacerWidth.narrow)
            Text("Regular").tag(MenuBarSpacerWidth.regular)
            Text("Wide").tag(MenuBarSpacerWidth.wide)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder private var icon: some View {
        if let item = instance.item {
            let appearance = SettingsPageAppearance.item(item)
            SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
        } else if instance.isCombined {
            SidebarIcon(
                symbolName: SettingsPageAppearance.combined.symbolName, tint: SettingsPageAppearance.combined.tint)
        } else {
            SidebarIcon(symbolName: "arrow.left.and.right", tint: .gray)
        }
    }

    static func title(of instance: MenuBarInstance) -> Text {
        if let item = instance.item {
            Text(item.title)
        } else if instance.isCombined {
            Text("Combined")
        } else {
            Text("Gap")
        }
    }

    private static let offOpacity = 0.6
}
