import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined page's "In the Menu Bar": the chosen readings, left to right reading top to
/// bottom, each with its style, options and a remove button, then an Add Reading menu.
///
/// Only what is shown is listed. Every reading in every style made a list of over sixty
/// switches in which users couldn't find the two or three they had turned on.
struct CombinedReadingsSection: View {
    let model: SettingsModel
    /// The row whose options popover is open.
    @State private var optionsRowID: String?

    private var combined: CombinedSettingsModel { model.combined }

    var body: some View {
        Section {
            if !combined.readings.isEmpty {
                DraggableRows(ids: combined.readings.map(\.id), rowHeight: CombinedSettingsPane.rowHeight) { id in
                    if let reading = combined.readings.first(where: { $0.id == id }) {
                        row(reading)
                    }
                }
                .onMoveRow { combined.moveReading($0, to: $1) }
                .formListRows()
            }
            HStack {
                CombinedAddReadingMenu(combined: combined)
                Spacer()
            }
        } header: {
            Text("In the Menu Bar")
        } footer: {
            Text("Shown left to right; drag to reorder. Modules that are off are left out.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ reading: CombinedSettingsModel.Reading) -> some View {
        HStack(spacing: 8) {
            DragHandle()
            CombinedReadingName(item: reading.item)
            Spacer(minLength: 8)
            stylePicker(reading)
            Button("Options") { optionsRowID = reading.id }
                .controlSize(.small)
                .accessibilityLabel(Text("\(name(reading)) Options"))
                .popover(isPresented: optionsBinding(reading.id), arrowEdge: .bottom) {
                    InstanceOptionsView(model: model, combinedEntryID: reading.entryID)
                }
            removeButton(reading)
        }
        .contextMenu {
            Button("Options") { optionsRowID = reading.id }
            Button("Add in Another Style") { combined.add(reading.item) }
                .disabled(combined.nextStyle(for: reading.item) == nil)
            Divider()
            Button("Remove") { remove(reading) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name(reading))
        .accessibilityActions { accessibilityActions(reading) }
    }

    /// The reading's style. The menu is dimmed when there is nothing else to choose: the item has
    /// one style, like VPN, or its other readings have the rest.
    private func stylePicker(_ reading: CombinedSettingsModel.Reading) -> some View {
        let selection = Binding(get: { reading.style }, set: { combined.setStyle($0, of: reading) })
        return Picker(selection: selection) {
            ForEach(reading.styles) { style in
                Text(style.displayName).tag(style)
            }
        } label: {
            Text("\(Text(reading.item.title)) Style")
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .disabled(reading.styles.count == 1)
    }

    private func removeButton(_ reading: CombinedSettingsModel.Reading) -> some View {
        Button {
            remove(reading)
        } label: {
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .imageScale(.large)
                .foregroundStyle(.secondary)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(Text("Remove"))
        .accessibilityLabel(Text("Remove \(name(reading))"))
    }

    @ViewBuilder private func accessibilityActions(_ reading: CombinedSettingsModel.Reading) -> some View {
        if let index = combined.readings.firstIndex(where: { $0.id == reading.id }) {
            if index > 0 {
                Button("Move Up") { combined.moveReading(reading.id, to: index - 1) }
            }
            if index < combined.readings.count - 1 {
                Button("Move Down") { combined.moveReading(reading.id, to: index + 1) }
            }
        }
        Button("Remove") { remove(reading) }
    }

    private func remove(_ reading: CombinedSettingsModel.Reading) {
        if optionsRowID == reading.id { optionsRowID = nil }
        withAnimation(.snappy(duration: 0.2)) { combined.remove(reading) }
    }

    /// "CPU, Graph": two readings of one item differ only in style.
    private func name(_ reading: CombinedSettingsModel.Reading) -> Text {
        Text("\(Text(reading.item.title)), \(Text(reading.style.displayName))")
    }

    private func optionsBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { optionsRowID == id }, set: { if !$0, optionsRowID == id { optionsRowID = nil } })
    }
}

/// A reading's icon and name, dimmed while there is nothing to draw, such as an ejected disk.
private struct CombinedReadingName: View {
    let item: MenuBarItem

    var body: some View {
        let appearance = SettingsPageAppearance.item(item)
        HStack(spacing: 8) {
            SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
                .saturation(item.isPresent ? 1 : 0)
            Text(item.title)
                .lineLimit(1)
                .foregroundStyle(item.isPresent ? .primary : .secondary)
            if !item.isPresent {
                Text("Not Available")
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(item.isPresent ? 1 : Self.absentOpacity)
        .accessibilityElement(children: .combine)
    }

    private static let absentOpacity = 0.6
}

/// Add Reading: a menu of the modules that are on, each with its items. One already shown is
/// ticked and can't be picked; its row's menu adds it in another style.
struct CombinedAddReadingMenu: View {
    let combined: CombinedSettingsModel

    var body: some View {
        Menu {
            ForEach(combined.addable) { module in
                let label = Label {
                    Text(type(of: module.feature).displayName)
                } icon: {
                    GaugeIcon.menuImage(type(of: module.feature).symbolName)
                }
                // A submenu with one item is a click for nothing.
                if module.items.count == 1, let item = module.items.first {
                    choice(item) { label }
                } else {
                    Menu {
                        ForEach(module.items) { item in
                            choice(item) { Text(item.title) }
                        }
                    } label: {
                        label
                    }
                }
            }
        } label: {
            Label("Add Reading", systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(ProminentMenuButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(combined.addable.isEmpty)
    }

    @ViewBuilder private func choice(_ item: MenuBarItem, @ViewBuilder label: () -> some View) -> some View {
        if combined.isShown(itemID: item.id) {
            Toggle(isOn: .constant(true), label: label)
                .disabled(true)
        } else {
            Button {
                withAnimation(.snappy(duration: 0.2)) { combined.add(item) }
            } label: {
                label()
            }
        }
    }
}

/// The look of a prominent button for a menu. macOS draws a menu with `.borderedProminent` as a
/// plain one, and in a form as grey text without a background, which reads as switched off.
private struct ProminentMenuButtonStyle: ButtonStyle {
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        // Grey in a window that isn't in front, like the system's prominent buttons.
        configuration.label
            .foregroundStyle(appearsActive ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                appearsActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                in: .rect(cornerRadius: 6)
            )
            .contentShape(.rect(cornerRadius: 6))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}
