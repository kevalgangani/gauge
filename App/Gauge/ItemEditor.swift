import GaugeCore
import GaugeUI
import SwiftUI

/// A module's items in the menu bar, as sections for its Settings page: the menu bar as it looks
/// now, the list of the module's items, and the style and options of the selected one.
///
/// `extra` gives the module's own rows for an item, or nil. They come below the look of the selected
/// item, and those of an item that isn't in the menu bar in a group of their own: Combined can read
/// it, and the dropdown follows them too. It is given the id of the item the list names, which stays
/// the same when a style of it is an item of its own.
struct ItemEditor: View {
    private let model: SettingsModel
    private let module: SettingsModel.Module
    private let extra: (_ itemID: String) -> AnyView?
    @State private var editor: ItemEditorModel
    @State private var isAdding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        model: SettingsModel, module: SettingsModel.Module,
        extra: @escaping (_ itemID: String) -> AnyView? = { _ in nil }
    ) {
        self.model = model
        self.module = module
        self.extra = extra
        _editor = State(initialValue: ItemEditorModel(settings: model, moduleID: module.id))
    }

    var body: some View {
        Section {
            MenuBarStrip(model: model) { $0.feature?.featureID == module.id }
        }
        Section {
            list
            addButton
        } header: {
            Text("Shown in the menu bar")
        } footer: {
            if !model.isModuleEnabled(module.id) {
                Text("This module is off. Turn it on in the sidebar to show its items.")
                    .foregroundStyle(.secondary)
            }
        }
        if let selected = editor.selected, let item = selected.item, let choices = editor.choices(for: selected) {
            if choices.all.count > 1 {
                Section("Style") {
                    StyleGrid(
                        model: model, choices: choices.all, selected: editor.choice(of: selected),
                        pick: editor.pick)
                }
            }
            Section {
                ItemOptions(model: model, target: .instance(selected.id))
                extra(choices.item.id)
            } header: {
                HStack {
                    Text("Options for \(Text(editor.title(of: selected) ?? item.title))")
                    Spacer()
                    ItemOptionsResetButton(model: model, target: .instance(selected.id))
                }
            }
        }
        ForEach(editor.addable.filter { !editor.isShown($0) }) { item in
            if let rows = extra(item.id) {
                Section {
                    rows
                } header: {
                    Text(item.title)
                }
            }
        }
    }

    // MARK: - The list

    @ViewBuilder private var list: some View {
        let rows = editor.rows
        if rows.isEmpty {
            Text("Nothing here is in the menu bar.")
                .foregroundStyle(.secondary)
        } else {
            ReorderableList(
                ids: rows.map(\.id), onMove: editor.move, onRemove: editor.remove, name: name,
                row: { id in
                    if let instance = rows.first(where: { $0.id == id }) { row(instance) }
                }
            )
            .onSelect(selected: editor.selected?.id, perform: editor.select)
        }
    }

    private func row(_ instance: MenuBarInstance) -> some View {
        HStack(spacing: 8) {
            if let item = instance.item, let options = model.options(instanceID: instance.id) {
                LiveMenuBarLabel(item: item, options: options)
                    .settingsPicture()
                    .frame(width: 154, alignment: .leading)
                    .clipped()
                    .dimmedWhileAway(!item.isPresent)
                ListedItemName(
                    title: editor.title(of: instance) ?? item.title,
                    style: editor.styleName(of: instance) ?? options.style.displayName, absentText: item.awayText,
                    absentHelp: item.awayHelp)
            }
        }
        .accessibilityHidden(true)
    }

    /// "CPU, Graph": two rows of one item differ only in style.
    private func name(_ id: String) -> Text {
        guard let instance = editor.rows.first(where: { $0.id == id }), let title = editor.title(of: instance),
            let style = editor.styleName(of: instance)
        else { return Text(verbatim: "") }
        return Text("\(Text(title)), \(Text(style))")
    }

    private var addButton: some View {
        AddButton(Text("Add Item")) { isAdding = true }
            .popover(isPresented: $isAdding, arrowEdge: .bottom) {
                AddItemPopover(
                    items: editor.addable, isShown: editor.isShown, canAdd: editor.canAdd,
                    add: { item in withAnimation(.listChange(reduceMotion: reduceMotion)) { editor.add(item) } })
            }
    }
}

/// An item of a list in Settings: its name, the name of its style, and whether it is away, such as an
/// ejected disk.
struct ListedItemName: View {
    let title: LocalizedStringResource
    let style: LocalizedStringResource
    /// Why the item isn't there now; nil for one that is.
    let absentText: LocalizedStringResource?
    /// What can be done about it, as a help tag.
    let absentHelp: LocalizedStringResource?

    var body: some View {
        HStack(spacing: 8) {
            (Text(title) + Text(verbatim: " ") + Text(style).foregroundStyle(.secondary)).lineLimit(1)
            if let absentText {
                Spacer(minLength: 0)
                Text(absentText).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
            }
        }
        .help(absentHelp.map { Text($0) } ?? Text(verbatim: ""))
    }
}

extension View {
    /// Dims an item in a list of Settings that isn't in the menu bar now: its module is off or, as for an
    /// ejected disk, it is away.
    func dimmedWhileAway(_ isAway: Bool) -> some View { opacity(isAway ? 0.5 : 1) }
}
