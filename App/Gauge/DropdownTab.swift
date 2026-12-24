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
    /// Whether the tab is the one that is open. It is built before that, and must not move the window then.
    var isOpen: () -> Bool = { true }
    @State private var asksToReset = false
    @Environment(\.settingsWindowSizer) private var windowSizer
    /// How high the page is when nothing of it is cut off.
    @State private var neededHeight: CGFloat?
    /// Whether it had time to find that height: macOS first makes some rows too high.
    @State private var isHeightFinal = false

    private var name: LocalizedStringResource { type(of: module.feature).displayName }

    var body: some View {
        PreviewColumns {
            Form {
                module.feature.settingsSections(in: .dropdown)
                sections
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
            Color.clear
                .onGeometryChange(for: CGFloat.self, of: \.size.height) {
                    neededHeight = $0
                    if isOpen() {
                        windowSizer?.open(module.id, needing: $0)
                    } else {
                        isHeightFinal = true
                    }
                }
        }
        .background { OpenTabReader(isOpen: isOpen) { $0 ? opened() : closed() } }
        .onDisappear(perform: closed)
        // The form draws this only behind itself.
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// A tab that was built before knows its height already, so the window needn't wait for it.
    private func opened() {
        if let neededHeight { windowSizer?.open(module.id, needing: neededHeight, isKnown: isHeightFinal) }
    }

    private func closed() {
        isHeightFinal = true
        windowSizer?.leave(module.id, isKnown: !model.opensDropdownTab)
    }

    // MARK: - Sections

    private var sections: some View {
        Section {
            ReorderableList(
                ids: customization.sectionStates.map(\.id),
                // The rows of a list are equally high, so one with a note makes room in all.
                rowHeight: customization.sections.contains { $0.note != nil } ? 46 : 34,
                onMove: { id, index in
                    customization.setOrder(
                        ListOrder.moving(id, to: index, in: customization.sectionStates.map(\.id)))
                },
                name: title, row: sectionRow)
        } header: {
            Text("Sections")
        } footer: {
            HStack {
                Text("Drag to reorder. The preview follows.").foregroundStyle(.secondary)
                Spacer()
                Button("Reset to Standard") { asksToReset = true }
                    // Never cut: in some languages the line beside it takes a third line instead.
                    .fixedSize()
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
            VStack(alignment: .leading, spacing: 1) {
                title(id)
                    .lineLimit(1)
                    .foregroundStyle(customization.isShown(id) ? .primary : .secondary)
                    .accessibilityHidden(true)
                if let note = customization.sections.first(where: { $0.id == id })?.note {
                    SectionNote(note: note) { model.destination = .module(module.id, $0) }
                }
            }
            Spacer()
            BareSwitch(title(id), isOn: customization.shownBinding(id))
                .controlSize(.mini)
        }
    }

    // MARK: - Contents

    @ViewBuilder private var contents: some View {
        let hasApps = customization.sections.contains { $0.id == DropdownSection.appsID }
        let rows = module.feature.settingsRows(in: .dropdownContents)
        if rows != nil || !customization.colorWells.isEmpty || hasApps {
            Section("Contents") {
                rows
                if !customization.colorWells.isEmpty { colors }
                if hasApps { AppShortcutsRow(customization: customization) }
            }
        }
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colours")
            ColorWells(customization.colorWells, color: colorBinding)
        }
    }

    private func colorBinding(_ well: DropdownColorWell) -> Binding<RGBAColor?> {
        Binding(
            get: { customization.palette.overrides[well.id] },
            set: { customization.setColor($0, wellID: well.id) })
    }
}

/// Says when the tab is opened, also with its window, and when it is left. A view of its own, so that the
/// tab isn't drawn again for that.
private struct OpenTabReader: View {
    let isOpen: () -> Bool
    let action: (Bool) -> Void

    var body: some View {
        let isOpen = isOpen()
        Color.clear
            .onAppear { if isOpen { action(true) } }
            .onChange(of: isOpen) { action(isOpen) }
    }
}

/// The options and, as wide as it is, the preview beside them, each scrolling by itself.
///
/// The third view isn't seen: it is as high as the higher of the two is when nothing of it is cut
/// off, whatever room there is.
private struct PreviewColumns: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 686, height: 588))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let preview = subviews[1].sizeThatFits(.unspecified)
        let width = max(bounds.width - preview.width, 0)
        let options = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: width, height: bounds.height))
        subviews[1].place(
            at: CGPoint(x: bounds.minX + width, y: bounds.minY),
            proposal: ProposedViewSize(width: preview.width, height: bounds.height))
        subviews[2].place(
            at: bounds.origin, proposal: ProposedViewSize(width: 0, height: max(options.height, preview.height)))
    }
}

/// The line below a section's name, which can link to another tab of the page.
private struct SectionNote: View {
    let note: LocalizedStringResource
    let open: (SettingsTab) -> Void

    var body: some View {
        let text = AttributedString(localized: note)
        let line = Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .environment(
                \.openURL,
                OpenURLAction { link in
                    guard let tab = SettingsTab(link: link) else {
                        // One that a translation got wrong is nothing macOS could open either.
                        return SettingsTab.isLink(link) ? .discarded : .systemAction
                    }
                    open(tab)
                    return .handled
                })
        // VoiceOver reads the line as one text; the action follows its link without looking for it.
        if let tab = text.runs.lazy.compactMap(\.link).compactMap(SettingsTab.init(link:)).first {
            line.accessibilityAction(named: Text(tab.title)) { open(tab) }
        } else {
            line
        }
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
                Text(DropdownSection.apps.title)
                Spacer(minLength: 12)
                icons(apps)
                addButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(DropdownSection.apps.title)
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
