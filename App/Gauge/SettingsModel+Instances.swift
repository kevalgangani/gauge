import AppKit
import GaugeCore
import GaugeUI

// MARK: - Instances

extension SettingsModel {
    /// The instance or spacer with `id`.
    func instance(id: String) -> MenuBarInstance? {
        instances.first { $0.id == id }
    }

    /// The module's instances its page lists, in menu bar order: those of its items with a page.
    /// Spacers belong to no module; they are arranged in General.
    func items(of module: Module) -> [MenuBarInstance] {
        let templateIDs = Set(module.templates.map(\.id))
        return instances.filter { templateIDs.contains($0.templateID) }
    }

    /// Adds an instance of `item` in `style` at `index` of `module`'s items, saves the menu
    /// bar order and redraws the menu bar. Returns the new instance's id.
    @discardableResult
    func addInstance(of item: MenuBarItem, style: MenuBarStyle, at index: Int, in module: Module) -> String {
        let ids = instances.filter { $0.templateID == item.id }.map(\.id)
        let id = MenuBarInstanceID.next(for: item.id, taken: ids)
        // The item's own instance keeps the look it had when last removed; a copy starts plain.
        if id != item.id { settings.removeInstanceSettings(itemID: id) }
        settings.setStyle(item.resolvedStyle(style), itemID: id)
        settings.setInstanceIDs(ids + [id], templateID: item.id)
        place(id, at: index, among: items(of: module).map(\.id))
        return id
    }

    /// Adds `item` once more after the module's other items, in the first style of its grid that
    /// none of them has. Returns the new instance's id, or nil when all are used.
    @discardableResult
    func addItem(_ item: MenuBarItem, in module: Module) -> String? {
        guard let choice = nextChoice(for: item, in: module), let item = entry(id: choice.itemID)?.item else {
            return nil
        }
        return addInstance(of: item, style: choice.style, at: .max, in: module)
    }

    /// The first style of `item`'s grid that no instance is drawn in; nil when all are used.
    func nextChoice(for item: MenuBarItem, in module: Module) -> StyleChoice? {
        guard let choices = ItemChoices(itemID: item.id, among: module.templates.map(\.item)) else { return nil }
        let used = instances.compactMap { instance in
            options(instanceID: instance.id).flatMap {
                choices.selected(itemID: instance.templateID, style: $0.style)?.id
            }
        }
        return choices.all.first { !used.contains($0.id) }
    }

    /// Adds a spacer at the end of the menu bar. Returns its id.
    @discardableResult
    func addSpacer() -> String {
        let id = MenuBarInstanceID.next(for: MenuBarInstanceID.spacerTemplateID, taken: settings.spacerIDs)
        settings.removeInstanceSettings(itemID: id)
        settings.spacerIDs += [id]
        settings.menuBarOrder = instances.map(\.id) + [id]
        apply()
        return id
    }

    /// Removes the instance or spacer `id` from the menu bar, with its own settings. The
    /// item's own instance (the template's id) keeps its style, value and appearance, as
    /// turning the item off does, so it comes back as it was.
    func removeInstance(_ id: String) {
        guard let instance = instance(id: id), !instance.isCombined else { return }
        if instance.isSpacer {
            settings.spacerIDs = settings.spacerIDs.filter { $0 != id }
            settings.removeInstanceSettings(itemID: id)
        } else {
            forget(instance)
        }
        settings.menuBarOrder = instances.map(\.id).filter { $0 != id }
        apply()
    }

    /// Moves the instance `id` to `index` of `module`'s items, saves the order and redraws
    /// the menu bar.
    func moveInstance(_ id: String, to index: Int, in module: Module) {
        place(id, at: index, among: items(of: module).map(\.id))
    }

    /// Welcome brings back the items it hid with a module's card, but not once the module's items have
    /// been changed, here or in its own options. One that is new or gone, such as a device, is no change.
    func forgetWhatWelcomeHid() {
        let known = knownInstances
        let shown = Dictionary(grouping: instances, by: \.templateID).mapValues { Set($0.map(\.id)) }
        knownInstances = Dictionary(
            entries.map { ($0.id, shown[$0.id] ?? []) }, uniquingKeysWith: { first, _ in first })
        for entry in entries where known[entry.id].map({ $0 != knownInstances[entry.id] }) ?? false {
            settings.setItemsHiddenByWelcome([], entry.feature.featureID)
        }
    }

    /// Takes an item's instance off the item's list, with its settings unless it is the item's own.
    private func forget(_ instance: MenuBarInstance) {
        let remaining = instances.filter { $0.templateID == instance.templateID && $0.id != instance.id }
        settings.setInstanceIDs(remaining.map(\.id), templateID: instance.templateID)
        if instance.id != instance.templateID { settings.removeInstanceSettings(itemID: instance.id) }
    }

    /// Saves the menu bar order with `id` placed at `index` among `siblings`, and applies it.
    private func place(_ id: String, at index: Int, among siblings: [String]) {
        settings.menuBarOrder = MenuBarOrder.placing(id, at: index, among: siblings, in: instances.map(\.id))
        apply()
    }

    /// Moves the instance `id` to where `target` is in the menu bar, as when its row is
    /// dragged onto that row, saves the new order and redraws the menu bar. Instances of
    /// modules that are off keep their place in the order. Unknown ids are ignored.
    func moveItem(_ id: String, onto target: String) {
        reorder(MenuBarOrder.moving(id, onto: target, in: instances.map(\.id)))
    }

    /// Moves the instance `id` to `index` in the menu bar order, saves it and redraws the
    /// menu bar. An unknown id is ignored.
    func moveItem(_ id: String, to index: Int) {
        reorder(MenuBarOrder.moving(id, to: index, in: instances.map(\.id)))
    }
}

// MARK: - Instance options

extension SettingsModel {
    /// How the instance `id` is drawn in the menu bar; nil for a spacer or an unknown id.
    func options(instanceID id: String) -> MenuBarOptions? {
        instanceOptions[id] ?? instance(id: id)?.item?.options(in: settings, instanceID: id)
    }

    /// Draws the instance `id` as `choice`, in the same place and with the same look.
    ///
    /// A choice can belong to another item, which Settings shows as a style of this one (see
    /// ``StyleChoices``). Then an instance of that item takes this one's place. Returns the id of
    /// the instance that is there now.
    @discardableResult
    func setChoice(_ choice: StyleChoice, instanceID id: String) -> String {
        guard let instance = instance(id: id), let item = entry(id: choice.itemID)?.item else { return id }
        guard item.id != instance.templateID else {
            setStyle(choice.style, instanceID: id)
            return id
        }
        let taken = instances.filter { $0.templateID == item.id }.map(\.id)
        let newID = MenuBarInstanceID.next(for: item.id, taken: taken)
        settings.setStyle(choice.style, itemID: newID)
        settings.setShowValue(settings.showValue(itemID: id), itemID: newID)
        settings.setAppearance(settings.appearance(itemID: id), itemID: newID)
        settings.setInstanceIDs(taken + [newID], templateID: item.id)
        forget(instance)
        settings.menuBarOrder = instances.map { $0.id == id ? newID : $0.id }
        apply()
        return newID
    }

    /// Changes the display style of the instance `id`.
    func setStyle(_ style: MenuBarStyle, instanceID id: String) {
        settings.setStyle(style, itemID: id)
        apply()
    }

    /// Shows or hides the value next to the instance's graph or meter.
    func setShowValue(_ isOn: Bool, instanceID id: String) {
        settings.setShowValue(isOn, itemID: id)
        apply()
    }

    /// Changes the instance's colour, graph width or text. Pass `updatesMenuBar: false` for a
    /// change that is one of many, such as a colour being dragged, and call
    /// ``updateMenuBarWhenSettled()``.
    func setAppearance(_ appearance: MenuBarAppearance, instanceID id: String, updatesMenuBar: Bool = true) {
        settings.setAppearance(appearance, itemID: id)
        apply(updatesMenuBar: updatesMenuBar)
    }

    /// Puts the instance's value, colour, width and text back to the defaults; its style stays.
    func resetOptions(instanceID id: String) {
        settings.setShowValue(false, itemID: id)
        settings.setAppearance(.standard, itemID: id)
        apply()
    }

    /// How wide the spacer `id` is.
    func spacerWidth(id: String) -> MenuBarSpacerWidth {
        spacerWidths[id] ?? settings.spacerWidth(id: id)
    }

    /// Changes how wide the spacer `id` is.
    func setSpacerWidth(_ width: MenuBarSpacerWidth, id: String) {
        settings.setSpacerWidth(width, id: id)
        apply()
    }

    /// Redraws the menu bar once changes stop coming. macOS's colour panel reports a colour many
    /// times a second while it is dragged and never says that the drag ended, and every redraw
    /// draws each item again.
    func updateMenuBarWhenSettled() {
        settledUpdate?.cancel()
        settledUpdate = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            } while NSEvent.pressedMouseButtons & 1 != 0
            self?.updateMenuBar()
        }
    }
}
