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
    }

    /// Every menu bar item of the features that can run on this Mac, shown or not, in menu
    /// bar order: the order saved in Settings, or feature order until the user moves one.
    private(set) var entries: [Entry]

    /// The features that can run on this Mac, in feature order.
    private(set) var modules: [Module]

    /// The tabs of each module's page. Worked out when the modules are listed, and not while a view
    /// is drawn: a module is asked for its rows to see whether it has any, and rows with live
    /// readings would then redraw the whole window at each reading.
    private(set) var moduleTabs: [FeatureID: [SettingsTab]] = [:]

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
    /// How each instance is drawn, by its id.
    private(set) var instanceOptions: [String: MenuBarOptions] = [:]
    /// How wide each spacer is, by its id.
    private(set) var spacerWidths: [String: MenuBarSpacerWidth] = [:]
    /// Each item's own options, for its shared warning.
    private(set) var itemOptions: [String: MenuBarOptions] = [:]
    /// Each item's instances when the settings were last read, none for one that is hidden.
    @ObservationIgnored var knownInstances: [String: Set<String>] = [:]
    /// The items whose alert is on.
    private(set) var alertItemIDs: Set<String> = []
    /// The redraw waiting for changes to stop coming; see ``updateMenuBarWhenSettled()``.
    @ObservationIgnored var settledUpdate: Task<Void, Never>?
    /// The shortcuts of the tools, which aren't features.
    @ObservationIgnored var toolShortcuts: [ActionShortcut] = []
    /// What the Settings window shows, or will when it opens.
    var destination: SettingsDestination = .general {
        didSet { if page != destination.page { page = destination.page } }
    }
    /// The page of ``destination``. It stays the same from tab to tab, so what needs only the page, such as
    /// the sidebar, isn't drawn again then.
    private(set) var page: SettingsDestination.Page = .general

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
            if !isOn { forgetDrawnHistory() }
            enqueueHistoryWork { await $0.setEnabled(isOn) }
        }
    }

    /// Whether the history store is open, so history can be cleared. False while history is off,
    /// until the store has been opened, and if it couldn't be opened.
    var isHistoryAvailable: Bool { historyRecorder.isAvailable }

    /// What ``shownItemIDs`` was when the items were last listed.
    @ObservationIgnored private var listedForItemIDs: Set<String> = []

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
        moduleTabs = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, tabsWithContent(of: $0)) })
        entries = ListOrder.arrange(modules.flatMap(\.entries), id: \.id, savedOrder: settings.menuBarOrder)
        readSettings()
        listedForItemIDs = shownItemIDs
    }

    /// The ids of the items in the menu bar, by themselves or as a reading of Combined.
    private var shownItemIDs: Set<String> {
        let combined = settings.isCombinedEnabled ? settings.combinedEntries.map(\.templateID) : []
        return Set(instances.map(\.templateID) + combined)
    }

    /// The tabs of `module`'s page: those with something on them.
    func tabs(of module: Module) -> [SettingsTab] {
        moduleTabs[module.id] ?? [.menuBar]
    }

    /// Re-reads the instances and every option from the store.
    private func readSettings() {
        instances = MenuBarLayout.instances(features: features, settings: settings, tools: controller.tools)
        forgetWhatWelcomeHid()
        combined.reload()
        moduleEnabled = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, settings.isModuleEnabled($0.id)) })
        var options: [String: MenuBarOptions] = [:]
        var widths: [String: MenuBarSpacerWidth] = [:]
        for instance in instances {
            if let item = instance.item {
                options[instance.id] = item.options(in: settings, instanceID: instance.id)
            } else if instance.isSpacer {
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
        // What an item offers, such as a limit, can depend on whether it is shown.
        if shownItemIDs != listedForItemIDs {
            refreshEntries()
        }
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

    // MARK: - History

    /// Deletes all recorded history.
    func clearHistory() {
        forgetDrawnHistory()
        let selection = controller.historySelection
        enqueueHistoryWork {
            await $0.clear()
            // Again: a graph may have loaded before the files were emptied.
            selection.forgetRecorded()
        }
    }

    /// Keeps the graphs from drawing what is about to be deleted.
    private func forgetDrawnHistory() {
        controller.historySelection.forgetRecorded()
    }

    /// Redraws the menu bar with the saved settings.
    func updateMenuBar() {
        controller.reload()
    }

    /// Saves `moved` as the menu bar order and applies it, unless nothing changed.
    func reorder(_ moved: [String]) {
        guard moved != instances.map(\.id) else { return }
        settings.menuBarOrder = moved
        entries = ListOrder.arrange(entries, id: \.id, savedOrder: moved)
        apply()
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
