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
    /// SF Symbol shown in Settings, `"cpu"`.
    public static let symbolName = "gauge.cpu"
    /// Colour of its tile in Settings.
    public static let tint = Color.blue
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Processor load, cores and the busiest processes.", bundle: .cpuFeature)

    /// Bundle identifier of the app "Open Activity Monitor" opens.
    static let activityMonitorBundleID = "com.apple.ActivityMonitor"

    /// The feature's observable state.
    let model: CPUModel
    /// The dropdown's options, shared by the detail and settings views.
    let preferences: CPUPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private var subscription: SamplerSubscription?
    /// How many views show the detail, such as the dropdown and a preview of it; it is open
    /// while this is above 0.
    private var openDetailCount = 0
    private var isDetailOpen: Bool { openDetailCount > 0 }
    private var freshness = HistoryFreshness()
    /// Reads GPU utilisation; `nil` for no GPU.
    let gpuReader: (any GPUReading)?
    /// Whether the GPU has reported statistics; see ``hasGPU``.
    private var foundGPU = false
    /// When the GPU was last asked whether it reports statistics, while it hadn't.
    private var gpuCheckedAt: ContinuousClock.Instant?
    /// Where the menu bar's items and the Combined item are saved, to know whether one shows
    /// the GPU.
    private let settings: SettingsStore
    /// The current time, for ``gpuRecheckInterval``; tests move it by hand.
    private let now: @MainActor () -> ContinuousClock.Instant
    /// Called when the items change on their own (the GPU found late).
    private var onItemsChange: (@MainActor () -> Void)?
    /// How long after a GPU that didn't answer it is asked again.
    static let gpuRecheckInterval: Duration = .seconds(60)

    /// Creates the feature, reading the CPU and the GPU from the system.
    public convenience init() {
        self.init(reader: SystemCPUReader(), gpuReader: SystemGPUReader())
    }

    /// Creates the feature with custom readers, for tests and previews. Without a
    /// `gpuReader` the GPU item, tile and chart don't appear.
    public convenience init(reader: any CPUReading, gpuReader: (any GPUReading)? = nil) {
        self.init(reader: reader, gpuReader: gpuReader, preferences: CPUPreferences())
    }

    /// Creates the feature with its options read from `preferences`.
    init(
        reader: any CPUReading, gpuReader: (any GPUReading)? = nil, preferences: CPUPreferences,
        settings: SettingsStore = SettingsStore(), now: @escaping @MainActor () -> ContinuousClock.Instant = { .now }
    ) {
        self.model = CPUModel(reader: reader, gpuReader: gpuReader)
        self.gpuReader = gpuReader
        self.settings = settings
        self.now = now
        self.preferences = preferences
        self.dropdownCustomization = CPUDropdown.customization(settings: settings)
        applyPreferences()
        // The pattern for Plan 2 features: the monitor owns the preferences and reacts to
        // changes that affect sampling through `onChange`; views observe them directly.
        preferences.onChange = { [weak self] in
            self?.preferencesDidChange()
        }
        model.readsGPU = { [weak self] in self?.needsGPU ?? false }
    }

    /// CPU counters exist on every supported Mac.
    public var isAvailable: Bool { true }

    /// The "CPU" item showing total load in every menu bar style, the "Load Average" item
    /// (off by default) showing the 1-minute load average, and on a Mac whose GPU reports
    /// statistics the "GPU" item (off by default).
    public var menuBarItems: [MenuBarItem] {
        [totalItem, loadItem] + (hasGPU ? [gpuItem] : [])
    }

    /// Whether the GPU reports statistics. Once it has, the answer stays, so the items don't
    /// come and go; until then it is asked again at most every ``gpuRecheckInterval``, so a
    /// first read that failed for a moment doesn't hide the GPU for the whole session.
    var hasGPU: Bool {
        if foundGPU { return true }
        guard let gpuReader else { return false }
        let current = now()
        if let checked = gpuCheckedAt, current - checked < Self.gpuRecheckInterval { return false }
        gpuCheckedAt = current
        foundGPU = gpuReader.read() != nil
        return foundGPU
    }

    /// Whether anything needs the GPU now: something shows it, or its alert is on. Only then is
    /// it read.
    private var needsGPU: Bool { showsGPU || (settings.alertEnabled(itemID: Self.gpuItemID) && hasGPU) }

    /// Whether anything shows the GPU now: one of its items in the menu bar, a GPU reading
    /// in the Combined item, or the open dropdown. Only then is it recorded.
    private var showsGPU: Bool {
        let inMenuBar = !settings.instanceIDs(templateID: Self.gpuItemID, default: false).isEmpty
        let inCombined =
            settings.isCombinedEnabled && settings.combinedEntries.contains { $0.templateID == Self.gpuItemID }
        return (isDetailOpen || inMenuBar || inCombined) && hasGPU
    }

    /// Reloads the items when a GPU missing so far answers.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        onItemsChange = onChange
    }

    /// Asks a GPU missing so far again (at most every ``gpuRecheckInterval``), reporting the
    /// items changed when it answers.
    private func recheckGPU() {
        guard !foundGPU, gpuReader != nil, hasGPU else { return }
        onItemsChange?()
    }

    /// The total-load item, shown by default.
    private var totalItem: MenuBarItem {
        let item = MenuBarItem(
            id: "cpu", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("Total processor load across all cores.", bundle: .cpuFeature),
            symbolName: Self.symbolName, tint: .blue, defaultEnabled: true,
            // A steady load still moves a few points between readings: off 5 points below.
            warningRule: WarningRule(
                comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                margin: 0.05),
            formatThreshold: { Formatters.percent($0) },
            reading: { [model] in Self.menuBarReading(model) })
        return item
    }

    /// The 1-minute load average item, off by default.
    private var loadItem: MenuBarItem {
        let title = LocalizedStringResource("Load Average", bundle: .cpuFeature)
        return MenuBarItem(
            id: Self.loadItemID, title: title, caption: LocalizedStringResource("Load", bundle: .cpuFeature),
            summary: LocalizedStringResource(
                "Runnable threads averaged over the last minute; the CPU is full at its core count.",
                bundle: .cpuFeature),
            symbolName: "gauge.load", tint: .indigo, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .graph, .histogram],
            warningRule: Self.loadWarningRule(coreCount: model.topology.coreCount),
            formatThreshold: { $0.formatted(.number.precision(.fractionLength(1))) },
            reading: { [model] in Self.loadReading(model) })
    }

    /// The Load Average item's id.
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
        AnyView(
            CPUDetailView(
                model: model, preferences: preferences, showsGPU: hasGPU, customization: dropdownCustomization))
    }

    /// The dropdown options: whether to show cores and how many top processes.
    public var settingsView: AnyView? { AnyView(CPUSettingsView(preferences: preferences)) }

    /// The dropdown options appear once, under the total-load item.
    public func settingsView(for itemID: String) -> AnyView? {
        itemID == Self.loadItemID || itemID == Self.gpuItemID ? nil : settingsView
    }

    /// "Open Activity Monitor".
    public var menuItems: [DropdownMenuItem] {
        let openActivityMonitor = DropdownMenuItem.openApplication(
            id: "activityMonitor", title: LocalizedStringResource("Open Activity Monitor", bundle: .cpuFeature),
            bundleIdentifier: Self.activityMonitorBundleID)
        return [openActivityMonitor]
    }

    /// The CPU history chart: total load on a fixed 0 to 100% axis.
    public var historyCharts: [HistoryChartSpec] {
        let total = HistoryLine(
            seriesKey: "cpu.total", label: LocalizedStringResource("Total", bundle: .cpuFeature),
            color: GaugeColor.userLoad)
        let chart = HistoryChartSpec(
            id: "cpu", title: Self.displayName, layout: .lines([total]), scale: .fixed(0...1),
            format: { Formatters.percent($0) })
        let load = HistoryLine(
            seriesKey: "cpu.load1", label: LocalizedStringResource("1 min", bundle: .cpuFeature),
            color: GaugeColor.userLoad)
        let loadChart = HistoryChartSpec(
            id: Self.loadItemID, title: LocalizedStringResource("Load Average", bundle: .cpuFeature),
            layout: .lines([load]), scale: .peak(floor: Double(max(model.topology.coreCount, 1))),
            format: { Self.formatLoad($0) })
        return [chart, loadChart] + (hasGPU ? [gpuChart] : [])
    }

    /// The total load, the 1-minute load average and GPU utilisation once per sample; nothing while stopped,
    /// stale, unavailable or still on the baseline.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let total = model.load?.total,
            freshness.isFresh(model.sampleStamp)
        else { return [] }
        let load = model.loadAverage.map { [HistoryValue("cpu.load1", $0.oneMinute)] } ?? []
        let gpu = (showsGPU ? model.gpu : nil).map { [HistoryValue(Self.gpuItemID, $0.deviceUtilization)] } ?? []
        return [HistoryValue("cpu.total", total)] + load + gpu
    }

    /// Samples on every tick of `sampler`, starting right away from a fresh baseline.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        model.reset()
        subscription = sampler.subscribe { [weak self, weak model] in
            await model?.sample()
            self?.recheckGPU()
        }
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
    /// Top Processes tile is turned off.
    public func detailDidOpen() {
        openDetailCount += 1
        applyPreferences()
        sampleNow()
    }

    /// Stops collecting per-process times, which are only shown in the detail view.
    public func detailDidClose() {
        openDetailCount = max(openDetailCount - 1, 0)
        guard openDetailCount == 0 else { return }
        applyPreferences()
    }

    /// Copies the process options into the model: sample processes only while the
    /// detail view is open and the tile lists at least one.
    private func applyPreferences() {
        model.processLimit = preferences.topProcessCount
        model.groupsProcesses = preferences.groupsProcesses
        model.includeProcesses = isDetailOpen && preferences.topProcessCount > 0
    }

    /// Applies changed options; samples right away when the open dropdown now needs more or
    /// other process rows than the last sample gathered, so they fill without waiting a tick.
    private func preferencesDidChange() {
        let wasSampling = model.includeProcesses
        let oldLimit = model.processLimit
        let wasGrouping = model.groupsProcesses
        applyPreferences()
        let rowsChanged = model.processLimit > oldLimit || model.groupsProcesses != wasGrouping
        if model.includeProcesses, !wasSampling || rowsChanged {
            sampleNow()
        }
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}
