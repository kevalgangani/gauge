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
                Text("Readings of modules that are off are left out.").font(.callout).foregroundStyle(.secondary)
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
                ListedItemName(title: reading.item.title, style: reading.styleName, isPresent: reading.isPresent)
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
    /// Whether the arrow keys go to the modules.
    @FocusState private var isChoosing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chosen: CombinedSettingsModel.AddableModule? {
        combined.addable.first { $0.id == moduleID } ?? combined.addable.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            modules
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

    /// As wide as the longest name.
    private var modules: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(combined.addable) { module in
                row(module)
            }
        }
        .fixedSize()
        .padding(6)
        // The arrow keys choose, as in the sidebar.
        .focusable(interactions: .edit)
        .focused($isChoosing)
        // The chosen one says it.
        .focusEffectDisabled()
        .onMoveCommand { direction in
            if let index = combined.addable.firstIndex(where: { $0.id == chosen?.id }) {
                let next = index + (direction == .down ? 1 : direction == .up ? -1 : 0)
                if combined.addable.indices.contains(next) { moduleID = combined.addable[next].id }
            }
        }
    }

    private func row(_ module: CombinedSettingsModel.AddableModule) -> some View {
        let isChosen = module.id == chosen?.id
        let appearance = SettingsPageAppearance.module(module.feature)
        return Button {
            isChoosing = true
            moduleID = module.id
        } label: {
            HStack(spacing: 7) {
                SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
                appearance.title
                Spacer(minLength: 12)
            }
            .padding(.horizontal, 6)
            .frame(height: 25)
            .foregroundStyle(
                isChosen ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary)
            )
            .background(isChosen ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appearance.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
