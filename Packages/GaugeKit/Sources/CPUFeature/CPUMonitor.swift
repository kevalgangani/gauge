import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Overall and per-core CPU load, plus the busiest processes.
///
/// This is the reference feature: new features copy its layout and naming — module
/// `<Name>Feature`, `Feature`-conforming class `<Name>Monitor`, plus:
/// - `Reader/` turns kernel counters into snapshots (`CPUReading`) and snapshots into
///   load figures (pure functions in `CPULoadCalculator.swift`).
/// - `Model/` holds observable state and updates it once per sampler tick.
/// - `Views/` render that state; they never read the system themselves.
public final class CPUMonitor: Feature {
    /// Stable identifier, `"cpu"`.
    public static let id: FeatureID = "cpu"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("CPU", bundle: .cpuFeature)
    /// Symbol shown in Settings.
    public static let symbolName = "gauge.cpu"
    /// Colour of its tile in Settings.
    public static let tint = Color.blue
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Processor load, cores and the busiest processes.", bundle: .cpuFeature)

    /// The feature's observable state.
    let model: CPUModel
    /// The dropdown's options, shared by the detail and settings views.
    let preferences: CPUPreferences
    /// The dropdown's sections, colours and apps row, changed on the Dropdown tab of Settings.
    public let dropdownCustomization: DropdownCustomization?
    private var subscription: SamplerSubscription?
    private var openDetails = DetailOpenCount()
    private var openPreviews = DetailOpenCount()
    private var freshness = HistoryFreshness()

    /// Creates the feature, reading the CPU from the system.
    public convenience init() {
        self.init(reader: SystemCPUReader())
    }

    /// Creates the feature with a custom reader, for tests and previews.
    public convenience init(reader: any CPUReading) {
        self.init(reader: reader, preferences: CPUPreferences())
    }

    /// Creates the feature with its options read from `preferences`.
    init(
        reader: any CPUReading, topology: CPUTopology = .current(), preferences: CPUPreferences,
        settings: SettingsStore = SettingsStore()
    ) {
        self.model = CPUModel(reader: reader, topology: topology)
        self.preferences = preferences
        self.dropdownCustomization = CPUDropdown.customization(settings: settings, preferences: preferences)
        applyPreferences()
        // The monitor reacts to the changes that affect sampling; views observe the preferences.
        preferences.processes.onChange = { [weak self] in
            self?.processOptionsDidChange()
        }
        dropdownCustomization?.onSectionsChange = { [weak self] in
            self?.processOptionsDidChange()
        }
    }

    /// CPU counters exist on every supported Mac.
    public var isAvailable: Bool { true }

    /// The "CPU" item showing total load in every menu bar style and the "Load Average" item
    /// (off by default) showing the 1-minute load average.
    public var menuBarItems: [MenuBarItem] { [totalItem, loadItem] }

    /// The GPU module, where CPU's dropdown used to show the GPU.
    public var relatedModules: [RelatedModule] { [CPUDropdown.gpuModule] }

    /// The total-load item, shown by default.
    private var totalItem: MenuBarItem {
        MenuBarItem(
            id: "cpu", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("Total processor load across all cores.", bundle: .cpuFeature),
            symbolName: Self.symbolName, tint: .blue, defaultEnabled: true,
            // A steady load still moves a few points between readings: off 5 points below.
            warningRule: WarningRule(
                comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                margin: 0.05),
            formatThreshold: { Formatters.percent($0) },
            reading: { [model] in Self.menuBarReading(model) })
    }

    /// The 1-minute load average item, off by default.
    private var loadItem: MenuBarItem {
        MenuBarItem(
            id: Self.loadItemID, title: LocalizedStringResource("Load Average", bundle: .cpuFeature),
            caption: LocalizedStringResource("Load", bundle: .cpuFeature),
            summary: LocalizedStringResource(
                "Runnable threads averaged over the last minute; the CPU is full at its core count.",
                bundle: .cpuFeature),
            symbolName: "gauge.load", tint: .indigo, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .graph, .histogram],
            warningRule: Self.loadWarningRule(coreCount: model.topology.coreCount),
            formatThreshold: { $0.formatted(.number.precision(.fractionLength(1))) },
            reading: { [model] in Self.loadReading(model) })
    }

    /// The Load Average item's id, also its history chart's.
    static let loadItemID = "cpu.load"

    /// Red above a load the user picks between 1 and twice the core count, 1.5 × the core
    /// count by default; off until turned on. A one-minute average moves only a few tenths
    /// between readings, so half a thread below the limit is clearly back inside.
    nonisolated static func loadWarningRule(coreCount: Int) -> WarningRule {
        let cores = Double(max(coreCount, 1))
        return WarningRule(
            comparison: .above, range: 1...(2 * cores), step: 0.5, defaultThreshold: 1.5 * cores,
            defaultEnabled: false, margin: 0.5)
    }

    /// The Load Average reading: the 1-minute load with two decimals, its history plotted
    /// from 0 to the core count (or the recent peak, if higher).
    static func loadReading(_ model: CPUModel) -> MenuBarReading {
        let load = model.displayedLoadAverage?.oneMinute
        let history = MenuBarReading.recent(model.loadAverageHistory.elements).map(\.oneMinute)
        let top = loadScaleTop(coreCount: model.topology.coreCount, history: history + (load.map { [$0] } ?? []))
        return MenuBarReading(
            valueText: load.map { formatLoad($0) }, fraction: load.map { min($0 / top, 1) },
            history: history, historyRange: 0...top, warningValue: load,
            reservedValueTexts: [formatLoad(88.88)])
    }

    /// The top of a load graph's scale: the core count, or the highest of `history` above it.
    nonisolated static func loadScaleTop(coreCount: Int, history: [Double]) -> Double {
        max(Double(max(coreCount, 1)), history.filter(\.isFinite).max() ?? 0)
    }

    /// A load average with two decimals, for example "2.41".
    nonisolated static func formatLoad(_ load: Double) -> String {
        load.formatted(.number.precision(.fractionLength(2)))
    }

    /// The menu bar reading for `model`: total load, its history, and the load fraction
    /// as the warning value.
    static func menuBarReading(_ model: CPUModel) -> MenuBarReading {
        let total = model.displayedLoad?.total
        return MenuBarReading(
            valueText: total.map { Formatters.percent($0) }, fraction: total,
            history: model.history.elements, historyRange: 0...1, warningValue: total,
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(CPUDetailView(model: model, preferences: preferences, customization: dropdownCustomization))
    }

    /// The options of the process list and the cores, among the dropdown's contents.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        guard group == .dropdownContents else { return nil }
        return AnyView(CPUSettingsRows(preferences: preferences, customization: dropdownCustomization))
    }

    /// Every option has its place in ``settingsRows(in:)``.
    public var settingsView: AnyView? { nil }

    /// "Open Activity Monitor".
    public var menuItems: [DropdownMenuItem] { [.openActivityMonitor] }

    /// The total load, and the 1 minute load average.
    public var historyCharts: [HistoryChartSpec] {
        [CPUHistoryCharts.usage, CPUHistoryCharts.loadAverage(coreCount: model.topology.coreCount)]
    }

    /// The total load and the 1-minute load average once per sample; nothing while stopped,
    /// stale, unavailable or still on the baseline.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let total = model.load?.total,
            freshness.isFresh(model.sampleStamp)
        else { return [] }
        let load = model.loadAverage.map { [HistoryValue("cpu.load1", $0.oneMinute)] } ?? []
        return [HistoryValue("cpu.total", total)] + load
    }

    /// Samples on every tick of `sampler`, starting right away from a fresh baseline.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        model.reset()
        subscription = sampler.subscribe { [weak model] in await model?.sample() }
        sampleNow()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Measures the next load from the next sample, not from the one before a pause.
    public func resetBaseline() {
        model.reset()
    }

    /// Starts collecting per-process times while the detail view is visible, unless the
    /// process list is turned off or its section hidden.
    public func detailDidOpen() {
        openDetails.open()
        applyPreferences()
        sampleNow()
    }

    /// Reads the processes once for the picture in Settings.
    public func previewDidOpen() {
        openPreviews.open()
        model.readProcessesAgain()
        applyPreferences()
        sampleNow()
    }

    public func previewDidClose() {
        guard openPreviews.close() else { return }
        applyPreferences()
    }

    /// Samples at once, without processes: the summary has no list of them.
    public func summaryDidOpen() { sampleNow() }

    /// Nothing went on for it.
    public func summaryDidClose() {}

    /// Stops collecting per-process times, which are only shown in the detail view.
    public func detailDidClose() {
        guard openDetails.close() else { return }
        applyPreferences()
    }

    /// Copies the process options into the model: sample processes only while the
    /// detail view is open and shows a list with at least one.
    private func applyPreferences() {
        model.processLimit = preferences.processes.topProcessCount
        model.groupsProcesses = preferences.processes.groupsProcesses
        model.readsProcessesOnce = openPreviews.isOpen && !openDetails.isOpen
        model.includeProcesses = (openDetails.isOpen || openPreviews.isOpen) && listsProcesses
    }

    /// Whether the dropdown has a list of processes.
    private var listsProcesses: Bool {
        preferences.processes.topProcessCount > 0
            && dropdownCustomization?.isShown(CPUDropdown.processes.id) != false
    }

    /// Applies changed options; samples right away when the open dropdown now needs more or
    /// other process rows than the last sample gathered, so they fill without waiting a tick.
    private func processOptionsDidChange() {
        let wasSampling = model.includeProcesses
        let oldLimit = model.processLimit
        let wasGrouping = model.groupsProcesses
        model.readProcessesAgain()
        applyPreferences()
        let rowsChanged = model.processLimit > oldLimit || model.groupsProcesses != wasGrouping
        if model.includeProcesses, !wasSampling || rowsChanged || model.readsProcessesOnce {
            sampleNow()
        }
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}
