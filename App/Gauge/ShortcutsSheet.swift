import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

/// Every keyboard shortcut Gauge can have, over the General page: each module's dropdown, Combined's,
/// and what the modules can do. Each is saved as soon as it is recorded.
struct ShortcutsSheet: View {
    let model: SettingsModel
    /// Less of it shows how longer texts of another language fit.
    var width: CGFloat = 480
    @Environment(DropdownHotkeys.self) private var hotkeys
    @Environment(\.dismiss) private var dismiss

    /// The window behind it is at least 672 points high with its toolbar; longer lists scroll.
    private static let height: CGFloat = 600

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(model.modulesWithHotkeyRow(hotkeys)) { module in
                        row(module.name, icon: module.appearance, name: DropdownHotkeys.name(for: module.id))
                    }
                    row(Self.combinedName, icon: .combined, name: DropdownHotkeys.combinedName)
                } header: {
                    header
                }
                Section {
                    ForEach(model.actionShortcuts) { action in
                        row(action.title, icon: action.appearance, name: action.id)
                    }
                } header: {
                    note("These work in any app too.")
                }
            }
            .formStyle(.grouped)
            footer
        }
        .frame(width: width, height: Self.height)
    }

    /// How far a line's middle is above its baseline.
    private nonisolated static let halfCapHeight = NSFont.preferredFont(forTextStyle: .body).capHeight / 2

    static let combinedName: LocalizedStringResource = "Combined"

    private func row(_ title: LocalizedStringResource, icon: SettingsPageAppearance, name: String) -> some View {
        // On the title's line, also when the row says below it why a shortcut was refused.
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            SidebarIcon(symbolName: icon.symbolName, tint: icon.tint)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Self.halfCapHeight }
                .accessibilityHidden(true)
            ModuleShortcutRow(model: model, title: title, name: name)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Keyboard shortcuts")
                .font(.title3.bold())
                .foregroundStyle(.primary)
            note("Press one in any app to open or close that dropdown.")
        }
        .padding(.bottom, 4)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.callout)
            .fontWeight(.regular)
            .foregroundStyle(.secondary)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            note("Use at least one of ⌘, ⌃ or ⌥, or a function key.")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(20)
        .overlay(alignment: .top) { Divider() }
    }
}

extension SettingsModel {
    /// A module as the list of hotkeys names it.
    struct HotkeyModule: Identifiable {
        let id: FeatureID
        let name: LocalizedStringResource
        let appearance: SettingsPageAppearance
    }

    /// Something a module does from any app, with the module's icon.
    struct ActionShortcut: Identifiable {
        let shortcut: FeatureShortcut
        let appearance: SettingsPageAppearance
        /// The name of the tool whose it is; nil for a module's.
        var toolName: LocalizedStringResource?
        var id: String { shortcut.id }
        /// What it is called away from the tool's own page.
        var title: LocalizedStringResource {
            guard let toolName else { return shortcut.title }
            let (tool, action) = (String(localized: toolName), String(localized: shortcut.title))
            // One that is called like its tool needs no more.
            return tool == action ? shortcut.title : "\(tool): \(action)"
        }
    }

    /// What the modules do by a shortcut of its own, in feature order.
    var actionShortcuts: [ActionShortcut] {
        features.flatMap { feature in
            feature.shortcuts.map { ActionShortcut(shortcut: $0, appearance: .module(feature)) }
        } + toolShortcuts
    }

    /// The modules with a row in the list of hotkeys, in the sidebar's order: those on this Mac, and
    /// those that aren't but still have one, saved on another Mac or before a module was split. It
    /// keeps its keys taken and may open a related module, so it has to be there to be cleared.
    func modulesWithHotkeyRow(_ hotkeys: DropdownHotkeys) -> [HotkeyModule] {
        let listed = features.filter { $0.isAvailable || hotkeys.hotkeys[$0.featureID] != nil }
            .map { HotkeyModule(id: $0.featureID, name: type(of: $0).displayName, appearance: .module($0)) }
        return Self.inSidebarOrder(listed, id: \.id)
    }

    /// The name of the module whose dropdown hotkey is called `name`, also of one that isn't on
    /// this Mac, or "Combined" for the Combined dropdown's.
    func moduleName(forHotkey name: String) -> String? {
        if name == DropdownHotkeys.combinedName { return String(localized: "Combined") }
        if let action = actionShortcuts.first(where: { $0.id == name }) {
            return String(localized: action.title)
        }
        return features.first { DropdownHotkeys.name(for: $0.featureID) == name }
            .map { String(localized: type(of: $0).displayName) }
    }
}
