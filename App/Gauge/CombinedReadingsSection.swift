import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined page's readings, left to right reading top to bottom, each with one control for its
/// style and look, and what adds another one.
///
/// Only what is shown is listed. Every reading in every style made a list of over sixty
/// switches in which users couldn't find the two or three they had turned on.
struct CombinedReadingsSection: View {
    let model: SettingsModel
    /// The row whose popover is open.
    @State private var openRowID: String?
    @State private var isAdding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var combined: CombinedSettingsModel { model.combined }

    var body: some View {
        Section {
            if !combined.readings.isEmpty {
                ReorderableList(
                    ids: combined.readings.map(\.id), onMove: combined.moveReading, onRemove: remove,
                    name: { id in reading(id).map(name) ?? Text(verbatim: "") },
                    row: { id in
                        if let reading = reading(id) { row(reading) }
                    })
            }
            addButton
        } header: {
            Text("Readings in the menu bar item")
        } footer: {
            if combined.hasReadingsOfModulesThatAreOff {
                Text("Readings of modules that are off are left out of the menu bar item.").font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func reading(_ id: String) -> CombinedSettingsModel.Reading? {
        combined.readings.first { $0.id == id }
    }

    private func row(_ reading: CombinedSettingsModel.Reading) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                SidebarIcon(symbolName: reading.item.symbolName, tint: reading.item.tint)
                    .saturation(reading.isPresent ? 1 : 0)
                ListedItemName(
                    title: reading.item.title, style: reading.styleName, absentText: reading.item.awayText,
                    absentHelp: reading.item.awayHelp)
            }
            .opacity(reading.isPresent ? 1 : Self.awayOpacity)
            // The row has the same name.
            .accessibilityHidden(reading.isPresent)
            Spacer(minLength: 8)
            control(reading)
        }
        .contextMenu {
            Button("Options") { openRowID = reading.id }
            Button("Add in Another Style") { combined.add(reading.item) }
                .disabled(combined.nextChoice(for: reading.item) == nil)
            Divider()
            Button("Remove") { remove(reading.id) }
        }
    }

    private static let awayOpacity = 0.6

    /// The reading as it is drawn. A click opens its styles and its look.
    private func control(_ reading: CombinedSettingsModel.Reading) -> some View {
        Button {
            openRowID = reading.id
        } label: {
            HStack(spacing: 6) {
                LiveMenuBarLabel(item: reading.label.item, options: reading.label.options)
                    .settingsPicture()
                    .frame(maxWidth: .infinity)
                    // One that is longer than its place, such as a network's name.
                    .clipped()
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 104, height: 22)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text("\(name(reading)) Options"))
        .popover(isPresented: openBinding(reading.id), arrowEdge: .bottom) {
            CombinedReadingPopover(model: model, readingID: reading.id)
        }
    }

    private var addButton: some View {
        Button {
            isAdding = true
        } label: {
            Label("Add Reading", systemImage: "plus")
        }
        .buttonStyle(.link)
        .disabled(combined.addable.isEmpty)
        .popover(isPresented: $isAdding, arrowEdge: .bottom) { CombinedAddReading(combined: combined) }
    }

    private func remove(_ id: String) {
        guard let reading = reading(id) else { return }
        if openRowID == id { openRowID = nil }
        withAnimation(.listChange(reduceMotion: reduceMotion)) { combined.remove(reading) }
    }

    /// "CPU, Graph": two readings of one item differ only in style.
    private func name(_ reading: CombinedSettingsModel.Reading) -> Text {
        Text("\(Text(reading.item.title)), \(Text(reading.styleName))")
    }

    private func openBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { openRowID == id }, set: { if !$0, openRowID == id { openRowID = nil } })
    }
}

/// The styles of a reading and, below them, its look.
struct CombinedReadingPopover: View {
    let model: SettingsModel
    /// ``CombinedSettingsModel/Reading/id``, which stays the same when the style changes.
    let readingID: String

    var body: some View {
        if let reading = model.combined.readings.first(where: { $0.id == readingID }) {
            Form {
                if reading.choices.all.count > 1 {
                    Section {
                        StyleGrid(
                            model: model, choices: reading.choices.all, selected: reading.choice,
                            unavailable: reading.unavailable, columns: 4,
                            pick: { model.combined.setChoice($0, of: reading) })
                    }
                }
                Section {
                    ItemOptions(model: model, target: .reading(readingID))
                    HStack {
                        Spacer()
                        ItemOptionsResetButton(model: model, target: .reading(readingID))
                    }
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 440)
        }
    }
}

/// Add Reading: the modules that are on, and the items of the one chosen among them.
struct CombinedAddReading: View {
    let combined: CombinedSettingsModel
    /// The module chosen last; before that, the first.
    @State private var moduleID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chosen: CombinedSettingsModel.AddableModule? {
        combined.addable.first { $0.id == moduleID } ?? combined.addable.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            AddReadingModules(
                modules: combined.addable, selection: Binding(get: { chosen?.id }, set: { moduleID = $0 }))
            Divider()
            AddItemList(
                items: chosen?.items ?? [], isShown: { combined.isShown(itemID: $0.id) },
                canAdd: { combined.nextChoice(for: $0) != nil },
                add: { item in withAnimation(.listChange(reduceMotion: reduceMotion)) { _ = combined.add(item) } }
            )
            .padding(10)
            .frame(width: 290)
        }
        .fixedSize()
    }
}

/// The modules to choose one from, as high as they need up to a limit, past which they scroll.
struct AddReadingModules: View {
    let modules: [CombinedSettingsModel.AddableModule]
    @Binding var selection: String?
    /// What the list has selected. A click below its last row clears that, which chooses nothing.
    @State private var selectedRow: String?

    static let maxHeight: CGFloat = 330
    private static let rowHeight: CGFloat = 28
    /// What the list leaves free above and below its rows, and at both sides of a name.
    private static let inset = CGSize(width: 18, height: 10)

    var body: some View {
        // A list takes whatever room it gets, so the names, unseen, say how wide it has to be.
        VStack(alignment: .leading, spacing: 0) { ForEach(modules, content: name) }
            .hidden()
            .padding(.horizontal, Self.inset.width)
            .frame(
                height: min(CGFloat(modules.count) * Self.rowHeight + 2 * Self.inset.height, Self.maxHeight),
                alignment: .top
            )
            .overlay {
                List(selection: $selectedRow) {
                    ForEach(modules) { name($0).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) }
                }
                // Not the sidebar's look: its rows are as high as System Settings says.
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .accessibilityLabel(Text("Modules"))
                .onChange(of: selectedRow, initial: true) { _, row in
                    if let row { selection = row } else { selectedRow = selection }
                }
            }
    }

    private func name(_ module: CombinedSettingsModel.AddableModule) -> some View {
        let appearance = SettingsPageAppearance.module(module.feature)
        return HStack(spacing: 7) {
            SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
            appearance.title.lineLimit(1)
        }
        .frame(height: Self.rowHeight)
    }
}
