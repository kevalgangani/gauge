import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

/// The Dropdown tab of a module's page: its sections, colours, app shortcuts and keyboard
/// shortcut, and the dropdown itself beside them, which follows every change.
struct DropdownTab: View {
    let model: SettingsModel
    let module: SettingsModel.Module
    let customization: DropdownCustomization
    @State private var asksToReset = false

    private var name: LocalizedStringResource { type(of: module.feature).displayName }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form {
                sections
                module.feature.settingsSections(in: .dropdown)
                contents
                Section {
                    ModuleShortcutRow(
                        model: model, title: "Shortcut", detail: "Opens this dropdown from any app.",
                        name: DropdownHotkeys.name(for: module.id))
                }
            }
            .formStyle(.grouped)
            ScrollView {
                DropdownPreview(model: model, module: module)
                    // The form's own margins; its shadow needs the room at the sides too.
                    .padding(.vertical, 20)
                    .padding(.trailing, 20)
                    .padding(.leading, 6)
            }
            .scrollIndicators(.never)
            .fixedSize(horizontal: true, vertical: false)
        }
        // The form draws this only behind itself.
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Sections

    private var sections: some View {
        Section {
            ReorderableList(
                ids: customization.sectionStates.map(\.id), rowHeight: 34,
                onMove: { id, index in
                    customization.setOrder(
                        MenuBarOrder.moving(id, to: index, in: customization.sectionStates.map(\.id)))
                },
                name: title, row: sectionRow)
        } header: {
            Text("Sections")
        } footer: {
            HStack {
                Text("Drag to reorder. The preview follows.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset to Standard") { asksToReset = true }
                    .disabled(customization.isStandard)
                    .confirmationDialog(
                        Text("Reset the \(Text(name)) dropdown?"), isPresented: $asksToReset
                    ) {
                        Button("Reset to Standard", role: .destructive) { customization.resetToStandard() }
                    } message: {
                        Text("Its sections, colours and app shortcuts go back to how they were at first.")
                    }
            }
        }
    }

    private func title(_ id: String) -> Text {
        customization.sections.first { $0.id == id }.map { Text($0.title) } ?? Text(verbatim: id)
    }

    private func sectionRow(_ id: String) -> some View {
        HStack {
            title(id)
                .lineLimit(1)
                .accessibilityHidden(true)
            Spacer()
            Toggle(isOn: customization.shownBinding(id)) { title(id) }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    // MARK: - Contents

    @ViewBuilder private var contents: some View {
        let hasApps = customization.sections.contains { $0.id == DropdownSection.appsID }
        if !customization.colorWells.isEmpty || hasApps {
            Section("Contents") {
                if !customization.colorWells.isEmpty { colors }
                if hasApps { AppShortcutsRow(customization: customization) }
            }
        }
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colours")
            FlowLayout(spacing: 14, lineSpacing: 10) {
                ForEach(customization.colorWells) { well in
                    VStack(spacing: 3) {
                        ColorPicker(selection: colorBinding(well), supportsOpacity: false) { Text(well.title) }
                            .labelsHidden()
                        Text(well.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func colorBinding(_ well: DropdownColorWell) -> Binding<Color> {
        Binding(
            get: { customization.color(well) },
            set: { color in
                if let color = color.rgbaColor { customization.setColor(color, wellID: well.id) }
            })
    }
}

/// The apps at the bottom of the dropdown: each one's icon, with a menu to take it out, and a
/// button that adds more.
private struct AppShortcutsRow: View {
    let customization: DropdownCustomization
    private let resolver = WorkspaceApplications()

    private static let iconSize: CGFloat = 24

    var body: some View {
        let apps = resolver.applications(customization.apps)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text("App shortcuts")
                Spacer(minLength: 12)
                icons(apps)
                addButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("App shortcuts")
                    Spacer(minLength: 12)
                    addButton
                }
                FlowLayout(spacing: 8, lineSpacing: 8) { icons(apps) }
            }
        }
    }

    private func icons(_ apps: [ResolvedApplication]) -> some View {
        ForEach(apps) { app in
            Menu {
                Button("Remove \(app.name)") { customization.setApps(customization.apps.filter { $0 != app.id }) }
            } label: {
                Image(nsImage: Self.icon(app))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(app.name)
            .accessibilityLabel(Text(verbatim: app.name))
        }
    }

    /// A menu draws its label's picture at the picture's own size.
    private static func icon(_ app: ResolvedApplication) -> NSImage {
        guard let icon = app.icon.copy() as? NSImage else { return app.icon }
        icon.size = NSSize(width: iconSize, height: iconSize)
        return icon
    }

    private var addButton: some View {
        Button("Add App") { customization.addApps(at: AppPicker.choose(allowsSeveral: true)) }
    }
}
