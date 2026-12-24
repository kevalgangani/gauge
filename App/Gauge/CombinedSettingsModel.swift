import Foundation
import GaugeCore
import GaugeUI
import Observation

/// Observable front for the Combined item's settings, used by its Settings page. Every change
/// is saved at once and `onChange` applies it to the menu bar.
///
/// The page lists only the chosen readings; ``addable`` is what its Add Reading menu offers.
/// Only modules that are on take part: their readings are listed and drawn, and only they
/// can be stacked in the dropdown. Readings of a module that is off stay saved for when it is
/// turned on again.
@MainActor
@Observable
final class CombinedSettingsModel {
    /// Whether the Combined item is on.
    private(set) var isEnabled = false
    /// The chosen readings, left to right.
    private(set) var readings: [Reading] = []
    /// Whether readings are saved that aren't listed, because their module is off.
    private(set) var hasReadingsOfModulesThatAreOff = false
    /// What can be added, by module in the sidebar's order.
    private(set) var addable: [AddableModule] = []
    /// The modules the dropdown can stack: the chosen ones in their order, then the others in the sidebar's.
    private(set) var dropdownRows: [any Feature] = []
    /// The ids of the modules the dropdown stacks, top to bottom.
    private(set) var dropdownIDs: [FeatureID] = []

    /// A chosen reading. Its row keeps its `id` when its style, and so its entry's id, changes.
    @MainActor
    struct Reading: Identifiable {
        nonisolated let id: String
        let label: CombinedLabelEntry
        /// The styles it can take, with the item Settings names it after.
        let choices: ItemChoices
        /// The one it is drawn as.
        let choice: StyleChoice?
        /// The ids of the choices other readings have: two readings never look the same.
        let unavailable: Set<String>

        var entryID: String { label.id }
        /// The item Settings names it after.
        var item: MenuBarItem { choices.item }
        /// The name of the style it is drawn in.
        var styleName: LocalizedStringResource { choice?.name ?? label.options.style.displayName }
        /// Whether what it shows is here now, unlike an ejected disk.
        var isPresent: Bool { label.item.isPresent }
    }

    /// A module in the Add Reading menu.
    struct AddableModule: Identifiable {
        let id: String
        let feature: any Feature
        let items: [MenuBarItem]
    }

    @ObservationIgnored private let features: [any Feature]
    @ObservationIgnored private let settings: SettingsStore
    /// The row id of each chosen reading, by its entry's id.
    @ObservationIgnored private var rowIDs: [String: String] = [:]
    @ObservationIgnored private var lastRowNumber = 0
    /// Applies a saved change to the menu bar.
    @ObservationIgnored var onChange: @MainActor () -> Void = {}

    init(features: [any Feature], settings: SettingsStore) {
        self.features = features
        self.settings = settings
        if !settings.keepsNoCombinedReadings { addStarterReadingsIfNone() }
        reload()
    }

    /// Reads everything again from the store, for example after a module was turned on or off.
    func reload() {
        isEnabled = settings.isCombinedEnabled
        readings = listedReadings()
        let itemsOff = features.filter { $0.isAvailable && !settings.isModuleEnabled($0.featureID) }
            .flatMap(\.menuBarItems).map(\.id)
        hasReadingsOfModulesThatAreOff = settings.combinedEntries.contains { itemsOff.contains($0.templateID) }
        let addable = CombinedLayout.addableItems(features: features, settings: settings).map {
            AddableModule(
                id: $0.feature.featureID.rawValue, feature: $0.feature, items: StyleChoices.listed($0.items))
        }
        self.addable = SettingsModel.inSidebarOrder(addable, id: \.feature.featureID)
        let modules = SettingsModel.inSidebarOrder(
            features.filter { $0.isAvailable && settings.isModuleEnabled($0.featureID) }, id: \.featureID)
        let chosen = CombinedLayout.dropdownFeatures(features: features, settings: settings)
        dropdownIDs = chosen.map(\.featureID)
        dropdownRows = chosen + modules.filter { !dropdownIDs.contains($0.featureID) }
    }

    private func listedReadings() -> [Reading] {
        let resolved = CombinedLayout.readings(features: features, settings: settings).compactMap { label in
            ItemChoices(itemID: label.item.id, among: label.feature.menuBarItems).map { choices in
                (label, choices, choices.selected(itemID: label.item.id, style: label.options.style))
            }
        }
        return resolved.map { label, choices, choice in
            // A saved style may look like another one, which the choice then is: neither is free.
            let others = resolved.filter { $0.0.id != label.id }.flatMap { [$0.0.id, $0.2?.id].compactMap(\.self) }
            return Reading(
                id: rowID(label.id), label: label, choices: choices, choice: choice,
                unavailable: Set(others).intersection(choices.all.map(\.id)))
        }
    }

    private func rowID(_ entryID: String) -> String {
        if let id = rowIDs[entryID] { return id }
        lastRowNumber += 1
        let id = "reading \(lastRowNumber)"
        rowIDs[entryID] = id
        return id
    }

    /// The readings drawn now, for the preview.
    var labelEntries: [CombinedLabelEntry] {
        CombinedLayout.labelEntries(features: features, settings: settings)
    }

    /// Turns the Combined item on or off. Turned on with no readings saved, it starts with
    /// ``CombinedLayout/starterEntries(features:settings:)``: with none it has nothing to draw,
    /// so it would be on but missing from the menu bar.
    func setEnabled(_ isOn: Bool) {
        settings.isCombinedEnabled = isOn
        // Turned on by hand, it has something to draw.
        if isOn { settings.keepsNoCombinedReadings = false }
        addStarterReadingsIfNone()
        apply()
    }

    /// Gives Combined its starter readings while it is on with none saved. Also run at
    /// launch, for settings saved that way before Combined started with readings.
    private func addStarterReadingsIfNone() {
        guard settings.isCombinedEnabled, settings.combinedEntries.isEmpty else { return }
        settings.combinedEntries = CombinedLayout.starterEntries(features: features, settings: settings)
    }

    /// Whether Combined is on but draws nothing (no reading chosen, or only readings of
    /// modules that are off), so the menu bar doesn't show it.
    var isOnWithoutReadings: Bool { isEnabled && labelEntries.isEmpty }

    // MARK: - Readings

    /// Whether a reading of the item `id` is chosen, in any style.
    func isShown(itemID id: String) -> Bool { readings.contains { $0.item.id == id } }

    /// What the next reading of `item` is drawn as: the first of its choices no reading has; nil
    /// when all are taken.
    func nextChoice(for item: MenuBarItem) -> StyleChoice? {
        let items = addable.flatMap(\.feature.menuBarItems)
        guard let choices = ItemChoices(itemID: item.id, among: items) else { return nil }
        let taken = readings.flatMap { [$0.entryID, $0.choice?.id].compactMap(\.self) }
        return choices.all.first { !taken.contains($0.id) }
    }

    /// Adds a reading of `item` at the end, as its ``nextChoice(for:)`` with the standard look.
    /// Returns the new reading's id, or nil when every choice is taken.
    @discardableResult
    func add(_ item: MenuBarItem) -> Reading.ID? {
        guard let choice = nextChoice(for: item) else { return nil }
        let entry = CombinedEntry(templateID: choice.itemID, style: choice.style)
        settings.removeCombinedEntrySettings(entryID: entry.id)
        settings.combinedEntries.append(entry)
        settings.keepsNoCombinedReadings = false
        apply()
        return rowID(entry.id)
    }

    /// Takes the reading out, with its look.
    func remove(_ reading: Reading) {
        settings.combinedEntries.removeAll { $0.id == reading.entryID }
        settings.removeCombinedEntrySettings(entryID: reading.entryID)
        rowIDs[reading.entryID] = nil
        apply()
    }

    /// Draws the reading as `choice`, in the same place and with the same look. Does nothing when
    /// another reading has it.
    func setChoice(_ choice: StyleChoice, of reading: Reading) {
        let entry = CombinedEntry(templateID: choice.itemID, style: choice.style)
        guard entry.id != reading.entryID, !reading.unavailable.contains(choice.id),
            let index = settings.combinedEntries.firstIndex(where: { $0.id == reading.entryID })
        else { return }
        settings.moveCombinedEntrySettings(from: reading.entryID, to: entry.id)
        settings.combinedEntries[index] = entry
        rowIDs[reading.entryID] = nil
        rowIDs[entry.id] = reading.id
        apply()
    }

    /// Moves the reading in the row `id` to `index`. Readings of modules that are off, which the
    /// page doesn't list, keep their places among the saved ones.
    func moveReading(_ id: String, to index: Int) {
        guard let moved = readings.first(where: { $0.id == id }) else { return }
        let saved = settings.combinedEntries
        let order = ListOrder.moving(
            moved.entryID, to: index, listed: readings.map(\.entryID), in: saved.map(\.id))
        settings.combinedEntries = ListOrder.arrange(saved, id: \.id, savedOrder: order)
        apply()
    }

    // MARK: - Dropdown

    /// The modules chosen for the dropdown, also those that are off, which have no row.
    private var chosenModules: [FeatureID] {
        CombinedLayout.dropdownModuleIDs(features: features, settings: settings)
    }

    /// Stacks the module `id` in the dropdown (at the bottom), or takes it out.
    func setDropdownIncluded(_ isOn: Bool, featureID id: FeatureID) {
        let others = chosenModules.filter { $0 != id }
        saveDropdown(isOn ? others + [id] : others)
    }

    /// Moves the module `id` to `index` of ``dropdownRows``. Only the order of the chosen ones is saved,
    /// and only when it changes: until then the list follows the readings. Those that are off keep their
    /// places in it.
    func moveDropdownModule(_ id: FeatureID, to index: Int) {
        let rows = ListOrder.moving(id.rawValue, to: index, in: dropdownRows.map(\.featureID.rawValue))
        let listed = dropdownIDs.map(\.rawValue)
        guard let place = rows.filter(listed.contains).firstIndex(of: id.rawValue) else { return }
        let chosen = chosenModules.map(\.rawValue)
        let moved = ListOrder.moving(id.rawValue, to: place, listed: listed, in: chosen)
        if moved != chosen { saveDropdown(moved.map(FeatureID.init(rawValue:))) }
    }

    private func saveDropdown(_ ids: [FeatureID]) {
        settings.combinedDropdownModules = ids
        apply()
    }

    // MARK: - Reading options

    /// How the reading `id` is drawn; nil when it isn't a reading of a module that is on.
    func options(entryID id: String) -> MenuBarOptions? {
        readings.first { $0.entryID == id }?.label.options
    }

    /// Shows or hides the value next to the reading's graph or meter.
    func setShowValue(_ isOn: Bool, entryID id: String) {
        settings.setCombinedShowValue(isOn, entryID: id)
        apply()
    }

    /// Changes the reading's colour, graph width or text; `updatesMenuBar` as in
    /// ``SettingsModel/setAppearance(_:instanceID:updatesMenuBar:)``.
    func setAppearance(_ appearance: MenuBarAppearance, entryID id: String, updatesMenuBar: Bool = true) {
        settings.setCombinedAppearance(appearance, entryID: id)
        apply(updatesMenuBar: updatesMenuBar)
    }

    /// Puts the reading's value, colour, width and text back to the defaults.
    func resetOptions(entryID id: String) {
        settings.removeCombinedEntrySettings(entryID: id)
        apply()
    }

    private func apply(updatesMenuBar: Bool = true) {
        reload()
        if updatesMenuBar { onChange() }
    }
}
