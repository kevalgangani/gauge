import GaugeCore
import GaugeUI
import HistoryKit
import Observation

/// Observable front for `SettingsStore` used by the Settings window. Every change is
/// persisted immediately and applied to the menu bar (`StatusBarController.reload()`,
/// since each status item renders a snapshot of its options) and to the sampler.
///
/// The menu bar holds *instances* of the features' items (see ``MenuBarInstanceID``) and
/// spacers; each instance has its own style and options, while an item's warning is shared
/// by all its instances. Features are *modules* that can be turned off as a whole.
@MainActor
@Observable
final class SettingsModel {
    /// A menu bar item (the template of its instances) together with the feature that
    /// contributes it.
    struct Entry: Identifiable {
        /// The item's id, which is also its first instance's id and settings key.
        let id: String
        let item: MenuBarItem
        let feature: any Feature

        @MainActor init(item: MenuBarItem, feature: any Feature) {
            self.id = item.id
            self.item = item
            self.feature = feature
        }
    }

    /// A feature that can run on this Mac, with its items, as one page in Settings.
    struct Module: Identifiable {
        let id: FeatureID
        let feature: any Feature
        /// The feature's items, in the feature's order.
        let entries: [Entry]

        @MainActor init(feature: any Feature, entries: [Entry]) {
            self.id = feature.featureID
            self.feature = feature
            self.entries = entries
        }

        /// The items set up as instances in the Menu Bar Items strips; device items are
        /// switched on and off in the feature's own options instead.
        @MainActor var templates: [Entry] { entries.filter(\.item.hasSettingsPage) }
    }

    /// Every menu bar item of the features that can run on this Mac, shown or not, in menu
    /// bar order: the order saved in Settings, or feature order until the user moves one.
    private(set) var entries: [Entry]

    /// The features that can run on this Mac, in feature order.
    private(set) var modules: [Module]

    /// Every instance and spacer, in menu bar order, including those of modules that are
    /// off (not shown, but keeping their place).
    private(set) var instances: [MenuBarInstance]

    /// The Combined item's page.
    @ObservationIgnored let combined: CombinedSettingsModel

    /// Every feature, also those that can't run on this Mac.
    @ObservationIgnored let features: [any Feature]
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored private let sampler: Sampler
    @ObservationIgnored let controller: StatusBarController

    /// Records history. Observable itself, so `isHistoryAvailable` updates the view.
    @ObservationIgnored private let historyRecorder: HistoryRecorder
    /// The last queued recorder call; each new one waits for it, so quick toggles apply in order.
    /// Internal so tests can await it.
    @ObservationIgnored private(set) var historyWork: Task<Void, Never>?

    private var moduleEnabled: [FeatureID: Bool] = [:]
    private var instanceOptions: [String: MenuBarOptions] = [:]
    private var spacerWidths: [String: MenuBarSpacerWidth] = [:]
    /// Each item's own options, for its shared warning.
    private(set) var itemOptions: [String: MenuBarOptions] = [:]
    /// The items whose alert is on.
    private(set) var alertItemIDs: Set<String> = []
    /// The module whose page the Settings window shows next, for a clicked alert.
    var requestedModule: FeatureID?

    /// Display unit for temperatures. Changing it redraws the menu bar, whose items read
    /// the unit when they are rebuilt.
    var temperatureUnit: TemperatureUnit {
        didSet {
            settings.temperatureUnit = temperatureUnit
            controller.reload()
        }
    }

    /// How often Gauge samples.
    var updateFrequency: UpdateFrequency {
        didSet {
            settings.updateFrequency = updateFrequency
            sampler.interval = updateFrequency.interval
        }
    }

    /// Whether monitoring is paused; not saved, so a relaunch resumes.
    var isPaused: Bool { controller.pause.isPaused }

    /// Pauses monitoring, or resumes it while paused.
    func togglePause() {
        controller.pause.toggle()
    }

    /// Whether history is recorded. Turning it off deletes the history files; turning it on
    /// opens the store again.
    var keepsHistory: Bool {
        didSet {
            settings.keepsHistory = keepsHistory
            let isOn = keepsHistory
            enqueueHistoryWork { await $0.setEnabled(isOn) }
        }
    }

    /// Whether the history store is open, so history can be cleared. False while history is off,
    /// until the store has been opened, and if it couldn't be opened.
    var isHistoryAvailable: Bool { historyRecorder.isAvailable }

    init(
        features: [any Feature], settings: SettingsStore, sampler: Sampler,
        controller: StatusBarController, historyRecorder: HistoryRecorder
    ) {
        self.entries = []
        self.modules = []
        self.instances = []
        self.features = features
        self.settings = settings
        self.sampler = sampler
        self.controller = controller
        self.historyRecorder = historyRecorder
        self.updateFrequency = settings.updateFrequency
        self.temperatureUnit = settings.temperatureUnit
        self.keepsHistory = settings.keepsHistory
        self.combined = CombinedSettingsModel(features: features, settings: settings)
        refreshEntries()
        combined.onChange = { [weak self] in self?.apply() }
    }

    /// Lists the features' items again, after one changed its items on its own (a device
    /// connected or went away), and re-reads their settings.
    func refreshEntries() {
        let available = features.filter(\.isAvailable)
        modules = available.map { feature in
            Module(feature: feature, entries: feature.menuBarItems.map { Entry(item: $0, feature: feature) })
        }
        entries = MenuBarOrder.arrange(modules.flatMap(\.entries), id: \.id, savedOrder: settings.menuBarOrder)
        readSettings()
    }

    /// Re-reads the instances and every option from the store.
    private func readSettings() {
        instances = MenuBarLayout.instances(features: features, settings: settings)
        combined.reload()
        moduleEnabled = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, settings.isModuleEnabled($0.id)) })
        var options: [String: MenuBarOptions] = [:]
        var widths: [String: MenuBarSpacerWidth] = [:]
        for instance in instances {
            if let item = instance.item {
                options[instance.id] = item.options(in: settings, instanceID: instance.id)
            } else {
                widths[instance.id] = settings.spacerWidth(id: instance.id)
            }
        }
        instanceOptions = options
        spacerWidths = widths
        itemOptions = Dictionary(
            entries.map { ($0.id, $0.item.options(in: settings)) }, uniquingKeysWith: { first, _ in first })
        alertItemIDs = Set(entries.filter { $0.item.isAlertOn(in: settings) }.map(\.id))
    }

    /// Re-reads the settings and redraws the menu bar with them unless told not to.
    func apply(updatesMenuBar: Bool = true) {
        readSettings()
        if updatesMenuBar {
            controller.reload()
        }
    }

    // MARK: - Items

    /// The entry for the item with `id`, if it exists on this Mac.
    func entry(id: String) -> Entry? {
        entries.first { $0.id == id }
    }

    /// Whether `item` has any instance in the menu bar (or would, were its module on).
    func isEnabled(_ item: MenuBarItem) -> Bool {
        instances.contains { $0.templateID == item.id }
    }

    /// Shows `item` in the menu bar, restoring the instances it had, or hides all of them.
    func setEnabled(_ isOn: Bool, _ item: MenuBarItem) {
        settings.setEnabled(isOn, itemID: item.id)
        apply()
    }

    /// Shows or hides several items at once, by id, and redraws the menu bar once. Ids of
    /// items this Mac doesn't have are ignored.
    func setEnabled(_ choices: [String: Bool]) {
        for entry in entries {
            guard let isOn = choices[entry.id] else { continue }
            settings.setEnabled(isOn, itemID: entry.id)
        }
        apply()
    }

    // MARK: - Modules

    /// Whether the module `id` is on.
    func isModuleEnabled(_ id: FeatureID) -> Bool {
        moduleEnabled[id] ?? true
    }

    /// Turns the module `id` on or off. Off, its items leave the menu bar and the feature
    /// stops; on again, the instances it had come back.
    func setModuleEnabled(_ isOn: Bool, _ id: FeatureID) {
        settings.setModuleEnabled(isOn, id)
        apply()
    }

    // MARK: - Instances

    /// The instance or spacer with `id`.
    func instance(id: String) -> MenuBarInstance? {
        instances.first { $0.id == id }
    }

    /// The module's instances in its Menu Bar Items strip, in menu bar order: those of its
    /// items with a page of their own, each followed by the spacers placed right after it.
    func strip(of module: Module) -> [MenuBarInstance] {
        let templateIDs = Set(module.templates.map(\.id))
        let members = Set(instances.filter { templateIDs.contains($0.templateID) }.map(\.id))
        let ids = MenuBarOrder.group(members, in: instances.map(\.id), isSpacer: MenuBarInstanceID.isSpacer)
        return ids.compactMap(instance(id:))
    }

    /// Adds an instance of `item` in `style` at `index` of `module`'s strip, saves the menu
    /// bar order and redraws the menu bar. Returns the new instance's id.
    @discardableResult
    func addInstance(of item: MenuBarItem, style: MenuBarStyle, at index: Int, in module: Module) -> String {
        var ids = instances.filter { $0.templateID == item.id }.map(\.id)
        let id = MenuBarInstanceID.next(for: item.id, taken: ids)
        // The item's own instance keeps the look it had when last removed; a copy starts plain.
        if id != item.id { settings.removeInstanceSettings(itemID: id) }
        settings.setStyle(item.resolvedStyle(style), itemID: id)
        ids.append(id)
        settings.setInstanceIDs(ids, templateID: item.id)
        place(id, at: index, among: strip(of: module).map(\.id))
        return id
    }

    /// Adds a spacer at `index` of `module`'s strip, or at the end of the menu bar without
    /// a module. Returns its id.
    @discardableResult
    func addSpacer(at index: Int = .max, in module: Module? = nil) -> String {
        let id = MenuBarInstanceID.next(for: MenuBarInstanceID.spacerTemplateID, taken: settings.spacerIDs)
        settings.removeInstanceSettings(itemID: id)
        settings.spacerIDs += [id]
        place(id, at: index, among: module.map { strip(of: $0).map(\.id) } ?? [])
        return id
    }

    /// Removes the instance or spacer `id` from the menu bar, with its own settings. The
    /// item's own instance (the template's id) keeps its style, value and appearance, as
    /// turning the item off does, so it comes back as it was.
    func removeInstance(_ id: String) {
        guard let instance = instance(id: id), !instance.isCombined else { return }
        if instance.isSpacer {
            settings.spacerIDs = settings.spacerIDs.filter { $0 != id }
        } else {
            let remaining = instances.filter { $0.templateID == instance.templateID && $0.id != id }.map(\.id)
            settings.setInstanceIDs(remaining, templateID: instance.templateID)
        }
        if instance.isSpacer || id != instance.templateID { settings.removeInstanceSettings(itemID: id) }
        settings.menuBarOrder = instances.map(\.id).filter { $0 != id }
        apply()
    }

    /// Moves the instance `id` to `index` of `module`'s strip, saves the order and redraws
    /// the menu bar.
    func moveInstance(_ id: String, to index: Int, in module: Module) {
        place(id, at: index, among: strip(of: module).map(\.id))
    }

    /// Saves the menu bar order with `id` placed at `index` among `siblings`, and applies it.
    private func place(_ id: String, at index: Int, among siblings: [String]) {
        let current = instances.map(\.id)
        let order = MenuBarOrder.placing(id, at: index, among: siblings, in: current)
        settings.menuBarOrder = order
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

    /// Saves `moved` as the menu bar order and applies it, unless nothing changed.
    private func reorder(_ moved: [String]) {
        guard moved != instances.map(\.id) else { return }
        settings.menuBarOrder = moved
        entries = MenuBarOrder.arrange(entries, id: \.id, savedOrder: moved)
        apply()
    }

    // MARK: - Instance options

    /// How the instance `id` is drawn in the menu bar; nil for a spacer or an unknown id.
    func options(instanceID id: String) -> MenuBarOptions? {
        instanceOptions[id] ?? instance(id: id)?.item?.options(in: settings, instanceID: id)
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

    /// Changes the instance's colour, graph width or text.
    func setAppearance(_ appearance: MenuBarAppearance, instanceID id: String) {
        settings.setAppearance(appearance, itemID: id)
        apply()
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

    // MARK: - History

    /// Deletes all recorded history.
    func clearHistory() {
        enqueueHistoryWork { await $0.clear() }
    }

    /// Redraws the menu bar with the saved settings.
    func updateMenuBar() {
        controller.reload()
    }

    /// Runs `work` on the recorder after every recorder call queued before it.
    private func enqueueHistoryWork(_ work: @escaping @MainActor (HistoryRecorder) async -> Void) {
        let historyRecorder = historyRecorder
        let previous = historyWork
        historyWork = Task {
            await previous?.value
            await work(historyRecorder)
        }
    }
}
