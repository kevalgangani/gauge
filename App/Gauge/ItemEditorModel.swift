import Foundation
import GaugeCore
import GaugeUI
import Observation

/// The styles one menu bar item can take in Settings: the tiles of its grid.
///
/// Settings shows some items as styles of another one (``MenuBarItem/presentedUnder``), so both
/// have the same grid and the same name there: those of the other one.
@MainActor
struct ItemChoices {
    /// The item Settings names and lists.
    let item: MenuBarItem
    /// Every tile, in order.
    let all: [StyleChoice]
    private let items: [MenuBarItem]

    /// The tiles for the item `itemID`, one of its module's `items`; nil when it isn't one.
    init?(itemID: String, among items: [MenuBarItem]) {
        guard let shown = items.first(where: { $0.id == itemID }) else { return nil }
        item = items.first { $0.id == shown.presentedUnder } ?? shown
        all = StyleChoices.choices(for: item, among: items)
        self.items = items
    }

    /// The tile that looks like the item `itemID` drawn in `style`.
    func selected(itemID: String, style: MenuBarStyle) -> StyleChoice? {
        StyleChoices.selected(itemID: itemID, style: style, in: all, items: items)
    }
}

/// The list of a module's items in the menu bar on its Settings page, and which of them the
/// style grid and the options below it are for. Changes are saved at once by ``SettingsModel``.
@MainActor
@Observable
final class ItemEditorModel {
    @ObservationIgnored let settings: SettingsModel
    @ObservationIgnored private let moduleID: FeatureID
    /// The row chosen last; it may be gone.
    private var chosenID: String?

    init(settings: SettingsModel, moduleID: FeatureID) {
        self.settings = settings
        self.moduleID = moduleID
    }

    /// Looked up each time: the modules are listed again when a disk or device comes or goes.
    private var module: SettingsModel.Module? { settings.modules.first { $0.id == moduleID } }

    /// The module's items, for what Add Item offers.
    private var items: [MenuBarItem] { module?.templates.map(\.item) ?? [] }

    /// The items in the menu bar, left to right.
    var rows: [MenuBarInstance] { module.map(settings.items(of:)) ?? [] }

    /// The selected row: the one chosen last or, before that and once it is gone, the first.
    var selected: MenuBarInstance? { rows.first { $0.id == chosenID } ?? rows.first }

    /// What Add Item lists.
    var addable: [MenuBarItem] { StyleChoices.listed(items).filter(\.isOfferedToAdd) }

    /// The tiles of the grid of `instance`.
    func choices(for instance: MenuBarInstance) -> ItemChoices? {
        ItemChoices(itemID: instance.templateID, among: items)
    }

    /// The tile `instance` is drawn as.
    func choice(of instance: MenuBarInstance) -> StyleChoice? {
        guard let options = settings.options(instanceID: instance.id) else { return nil }
        return choices(for: instance)?.selected(itemID: instance.templateID, style: options.style)
    }

    /// The name of `instance`'s item, as Settings lists it.
    func title(of instance: MenuBarInstance) -> LocalizedStringResource? { choices(for: instance)?.item.title }

    /// The name of the style `instance` is drawn in.
    func styleName(of instance: MenuBarInstance) -> LocalizedStringResource? { choice(of: instance)?.name }

    /// Whether `item` is in the menu bar, in any style.
    func isShown(_ item: MenuBarItem) -> Bool { rows.contains { choices(for: $0)?.item.id == item.id } }

    /// Whether `item` has a style left to add it in.
    func canAdd(_ item: MenuBarItem) -> Bool {
        module.flatMap { settings.nextChoice(for: item, in: $0) } != nil
    }

    /// Selects the row `id`.
    func select(_ id: String) {
        chosenID = id
    }

    /// Adds `item` and selects it.
    func add(_ item: MenuBarItem) {
        if let module, let id = settings.addItem(item, in: module) { chosenID = id }
    }

    /// Draws the selected item as `choice`.
    func pick(_ choice: StyleChoice) {
        if let selected { chosenID = settings.setChoice(choice, instanceID: selected.id) }
    }

    /// Moves the row `id` to `index`.
    func move(_ id: String, to index: Int) {
        // Pinned first: with nothing chosen yet, the selection would jump to the new first row.
        chosenID = selected?.id
        if let module { settings.moveInstance(id, to: index, in: module) }
    }

    /// Takes the row `id` out of the menu bar. The selected one hands the selection to the next.
    func remove(_ id: String) {
        let ids = rows.map(\.id)
        if id == selected?.id, let index = ids.firstIndex(of: id) {
            let rest = ids.filter { $0 != id }
            chosenID = rest.isEmpty ? nil : rest[min(index, rest.count - 1)]
        } else {
            chosenID = selected?.id
        }
        settings.removeInstance(id)
    }
}
