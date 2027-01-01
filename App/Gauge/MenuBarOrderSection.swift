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
                .foregroundStyle(.secondary)
        }
    }

    private static let rowHeight: CGFloat = 36

    private var change: Animation? { .listChange(reduceMotion: reduceMotion) }

    /// Gaps and items can be removed here; Combined is switched off in the sidebar.
    private static func isRemovable(_ instance: MenuBarInstance) -> Bool { !instance.isCombined }

    @ViewBuilder private func row(_ id: String) -> some View {
        if let instance = model.instance(id: id) {
            MenuBarOrderRow(
                instance: instance, style: styleName(of: instance),
                state: Self.state(of: instance, isModuleOn: isModuleOn(instance)), help: instance.item?.awayHelp,
                spacerWidth: Binding(
                    get: { model.spacerWidth(id: id) }, set: { model.setSpacerWidth($0, id: id) }))
        }
    }

    /// The style, where the user chooses one: two items of a module can differ in nothing else.
    private func styleName(of instance: MenuBarInstance) -> LocalizedStringResource? {
        model.options(instanceID: instance.id)?.style.displayName
    }

    /// "CPU, Graph, Off" for VoiceOver.
    private func name(_ id: String) -> Text {
        guard let instance = model.instance(id: id) else { return Text(verbatim: "") }
        let title = MenuBarOrderRow.title(of: instance)
        let state = Self.state(of: instance, isModuleOn: isModuleOn(instance))
        return switch (styleName(of: instance), state) {
        case (let style?, let state?): Text("\(title), \(Text(style)), \(Text(state))")
        case (let word?, nil), (nil, let word?): Text("\(title), \(Text(word))")
        case (nil, nil): title
        }
    }

    private func isModuleOn(_ instance: MenuBarInstance) -> Bool {
        instance.feature.map { model.isModuleEnabled($0.featureID) } ?? true
    }

    /// Why an item in the list isn't in the menu bar now; nil for one that is.
    private static func state(of instance: MenuBarInstance, isModuleOn: Bool) -> LocalizedStringResource? {
        if let text = instance.item?.awayText { return text }
        if let tool = instance.tool { return tool.isEnabled ? nil : "Off" }
        return isModuleOn ? nil : "Off"
    }
}

/// One row of the menu bar order: the item's icon, name and style, dimmed while its module is off, or
/// a gap and its width.
private struct MenuBarOrderRow: View {
    let instance: MenuBarInstance
    let style: LocalizedStringResource?
    /// Why it isn't in the menu bar now, such as a device that isn't connected.
    let state: LocalizedStringResource?
    /// What can be done about that, as a help tag.
    let help: LocalizedStringResource?
    @Binding var spacerWidth: MenuBarSpacerWidth

    var body: some View {
        let isActive = state == nil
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
            } else if let state {
                Text(state)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .dimmedWhileAway(!isActive)
        .help(help.map { Text($0) } ?? Text(verbatim: ""))
    }

    private var widthPicker: some View {
        Picker("Width", selection: $spacerWidth) {
            Text(LocalizedStringResource("gap.width.narrow", defaultValue: "Narrow")).tag(MenuBarSpacerWidth.narrow)
            Text(LocalizedStringResource("gap.width.regular", defaultValue: "Regular")).tag(MenuBarSpacerWidth.regular)
            Text(LocalizedStringResource("gap.width.wide", defaultValue: "Wide")).tag(MenuBarSpacerWidth.wide)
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
        } else if let tool = instance.tool {
            SidebarIcon(symbolName: tool.menuBarSymbolName, tint: SettingsPageAppearance.tool(tool.menuBarID).tint)
        } else {
            SidebarIcon(symbolName: "arrow.left.and.right", tint: .gray)
        }
    }

    static func title(of instance: MenuBarInstance) -> Text {
        if let item = instance.item {
            Text(item.title)
        } else if instance.isCombined {
            Text("Combined")
        } else if let tool = instance.tool {
            Text(tool.menuBarTitle)
        } else {
            Text("Gap")
        }
    }
}
