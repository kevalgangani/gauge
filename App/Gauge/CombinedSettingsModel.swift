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
    /// What can be added, by module in feature order.
    private(set) var addable: [AddableModule] = []
    /// The modules the dropdown can stack, chosen ones first in their order.
    private(set) var dropdownRows: [any Feature] = []
    /// The ids of the modules the dropdown stacks, top to bottom.
    private(set) var dropdownIDs: [FeatureID] = []

    /// A chosen reading. Its row keeps its `id` when its style, and so its entry's id, changes.
    @MainActor
    struct Reading: Identifiable {
        nonisolated let id: String
        let label: CombinedLabelEntry
        /// The styles its row offers: its own and those no other reading of its item has.
        let styles: [MenuBarStyle]

        var entryID: String { label.id }
        var item: MenuBarItem { label.item }
        var style: MenuBarStyle { label.options.style }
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
        addStarterReadingsIfNone()
        reload()
    }

    /// Reads everything again from the store, for example after a module was turned on or off.
    func reload() {
        isEnabled = settings.isCombinedEnabled
        let labels = CombinedLayout.readings(features: features, settings: settings)
        readings = labels.map { label in
            let others = labels.filter { $0.item.id == label.item.id && $0.id != label.id }.map(\.options.style)
            let styles = label.item.supportedStyles.filter { $0 == label.options.style || !others.contains($0) }
            return Reading(id: rowID(label.id), label: label, styles: styles)
        }
        addable = CombinedLayout.addableItems(features: features, settings: settings).map {
            AddableModule(id: $0.feature.featureID.rawValue, feature: $0.feature, items: $0.items)
        }
        let modules = features.filter { $0.isAvailable && settings.isModuleEnabled($0.featureID) }
        let chosen = CombinedLayout.dropdownFeatures(features: features, settings: settings)
        dropdownIDs = chosen.map(\.featureID)
        dropdownRows = chosen + modules.filter { !dropdownIDs.contains($0.featureID) }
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

    /// The style the next reading of `item` gets: its default, or the first none of its readings
    /// has; nil when all are taken.
    func nextStyle(for item: MenuBarItem) -> MenuBarStyle? {
        let taken = readings.filter { $0.item.id == item.id }.map(\.style)
        return ([item.resolvedStyle(nil)] + item.supportedStyles).first { !taken.contains($0) }
    }

    /// Adds a reading of `item` at the end, in its next free style with the standard look.
    func add(_ item: MenuBarItem) {
        guard let style = nextStyle(for: item) else { return }
        let entry = CombinedEntry(templateID: item.id, style: style)
        settings.removeCombinedEntrySettings(entryID: entry.id)
        settings.combinedEntries.append(entry)
        apply()
    }

    /// Takes the reading out, with its look.
    func remove(_ reading: Reading) {
        settings.combinedEntries.removeAll { $0.id == reading.entryID }
        settings.removeCombinedEntrySettings(entryID: reading.entryID)
        rowIDs[reading.entryID] = nil
        apply()
    }

    /// Draws the reading in `style`, in the same place and with the same look.
    func setStyle(_ style: MenuBarStyle, of reading: Reading) {
        guard style != reading.style, reading.styles.contains(style),
            let index = settings.combinedEntries.firstIndex(where: { $0.id == reading.entryID })
        else { return }
        let entry = CombinedEntry(templateID: reading.item.id, style: style)
        settings.moveCombinedEntrySettings(from: reading.entryID, to: entry.id)
        settings.combinedEntries[index] = entry
        rowIDs[reading.entryID] = nil
        rowIDs[entry.id] = reading.id
        apply()
    }

    /// Moves the reading in the row `id` to `index`. Readings of modules that are off, which the
    /// page doesn't list, keep their places among the saved ones.
    func moveReading(_ id: String, to index: Int) {
        let order = MenuBarOrder.moving(id, to: index, in: readings.map(\.id))
        var moved = order.compactMap { id in readings.first { $0.id == id }?.label.entry }[...]
        let listed = Set(readings.map(\.entryID))
        settings.combinedEntries = settings.combinedEntries.map { entry in
            listed.contains(entry.id) ? moved.popFirst() ?? entry : entry
        }
        apply()
    }

    // MARK: - Dropdown

    /// Stacks the module `id` in the dropdown (at the bottom), or takes it out.
    func setDropdownIncluded(_ isOn: Bool, featureID id: FeatureID) {
        let others = dropdownIDs.filter { $0 != id }
        saveDropdown(isOn ? others + [id] : others)
    }

    /// Moves dropdown rows as a list's drag does; only the chosen modules' order is saved.
    func moveDropdownRows(fromOffsets source: IndexSet, toOffset destination: Int) {
        var moved = dropdownRows.map(\.featureID)
        moved.move(fromOffsets: source, toOffset: destination)
        saveDropdown(moved.filter(dropdownIDs.contains))
    }

    /// Moves the chosen module `id` one place up (`-1`) or down (`1`), for VoiceOver.
    func moveDropdownModule(_ id: FeatureID, by offset: Int) {
        saveDropdown(Self.moving(id, by: offset, in: dropdownIDs))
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

    /// Changes the reading's colour, graph width or text.
    func setAppearance(_ appearance: MenuBarAppearance, entryID id: String) {
        settings.setCombinedAppearance(appearance, entryID: id)
        apply()
    }

    /// Puts the reading's value, colour, width and text back to the defaults.
    func resetOptions(entryID id: String) {
        settings.removeCombinedEntrySettings(entryID: id)
        apply()
    }

    private func apply() {
        reload()
        onChange()
    }

    /// `ids` with `id` moved `offset` places, clamped to the list.
    static func moving<ID: Equatable>(_ id: ID, by offset: Int, in ids: [ID]) -> [ID] {
        guard let index = ids.firstIndex(of: id) else { return ids }
        var moved = ids
        moved.remove(at: index)
        moved.insert(id, at: min(max(index + offset, 0), moved.count))
        return moved
    }
}
