import GaugeCore
import GaugeUI
import SwiftUI

/// Memory in use, memory pressure, the breakdown of used memory and the largest processes.
///
/// Copies `CPUMonitor`'s layout: `Reader/` (snapshots and pure calculations), `Model/`
/// (observable state) and `Views/`.
public final class MemoryMonitor: Feature {
    /// Stable identifier, `"memory"`.
    public static let id: FeatureID = "memory"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Memory", bundle: .memoryFeature)
    /// SF Symbol shown in Settings, `"memorychip"`.
    public static let symbolName = "gauge.memory"
    /// Colour of its tile in Settings.
    public static let tint = Color.green
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Memory use, pressure and the busiest processes.", bundle: .memoryFeature)

    /// Bundle identifier of the app "Open Activity Monitor" opens.
    static let activityMonitorBundleID = "com.apple.ActivityMonitor"

    /// The feature's observable state.
    let model: MemoryModel
    /// The dropdown's options, shared by the detail and settings views.
    let preferences: MemoryPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private var subscription: SamplerSubscription?
    /// How many views show the detail, such as the dropdown and a preview of it; it is open
    /// while this is above 0.
    private var openDetailCount = 0
    private var isDetailOpen: Bool { openDetailCount > 0 }
    private var freshness = HistoryFreshness()

    /// Creates the feature. Pass a custom `reader` only in tests or previews.
    public convenience init(reader: any MemoryReading = SystemMemoryReader()) {
        self.init(reader: reader, preferences: MemoryPreferences())
    }

    /// Creates the feature with its options read from `preferences`.
    init(reader: any MemoryReading, preferences: MemoryPreferences, settings: SettingsStore = SettingsStore()) {
        self.model = MemoryModel(reader: reader)
        self.preferences = preferences
        self.dropdownCustomization = MemoryDropdown.customization(settings: settings)
        applyPreferences()
        preferences.onChange = { [weak self] in
            self?.preferencesDidChange()
        }
    }

    /// VM statistics exist on every supported Mac.
    public var isAvailable: Bool { true }

    /// The "Memory" item showing used memory in every menu bar style (high pressure shows
    /// only through the warning colour), and two items off by default: Page Activity and
    /// Used and Free.
    public var menuBarItems: [MenuBarItem] {
        [usedItem, pagesItem, usedFreeItem]
    }

    /// The Memory item's id.
    static let usedItemID = "memory"
    /// The Page Activity item's id.
    static let pagesItemID = "memory.pages"
    /// The Used and Free item's id.
    static let usedFreeItemID = "memory.usedFree"

    private var usedItem: MenuBarItem {
        MenuBarItem(
            id: Self.usedItemID, title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource(
                "Memory in use. Turns red when memory pressure is high.", bundle: .memoryFeature),
            symbolName: Self.symbolName, tint: .green, defaultEnabled: true,
            warningRule: .onOff(defaultEnabled: true),
            warningSwitchTitle: LocalizedStringResource(
                "Highlight when memory pressure is high", bundle: .memoryFeature),
            alertReason: LocalizedStringResource(
                "Memory pressure has been high for 30 seconds.", bundle: .memoryFeature),
            reading: { [model] in Self.menuBarReading(model) })
    }

    private var pagesItem: MenuBarItem {
        MenuBarItem(
            id: Self.pagesItemID, title: LocalizedStringResource("Page Activity", bundle: .memoryFeature),
            caption: LocalizedStringResource("Pages", bundle: .memoryFeature),
            summary: LocalizedStringResource(
                "Two dots: the top fills while memory is read in from disk, the bottom while it is written out.",
                bundle: .memoryFeature),
            symbolName: "gauge.memory.pages", tint: .green, defaultEnabled: false, supportedStyles: [.value],
            presentedUnder: Self.usedItemID,
            styleNames: [.value: LocalizedStringResource("Activity Dots", bundle: .memoryFeature)],
            reading: { [model] in Self.pagesReading(model) })
    }

    private var usedFreeItem: MenuBarItem {
        let stack = LocalizedStringResource("Stack", bundle: .memoryFeature)
        let twoBars = LocalizedStringResource("Two Bars", bundle: .memoryFeature)
        return MenuBarItem(
            id: Self.usedFreeItemID, title: LocalizedStringResource("Used and Free", bundle: .memoryFeature),
            caption: Self.displayName,
            summary: LocalizedStringResource(
                "Memory used over memory free, on two lines.", bundle: .memoryFeature),
            symbolName: Self.symbolName, tint: .green, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .bar], presentedUnder: Self.usedItemID,
            styleNames: [.value: stack, .labelValue: stack, .bar: twoBars], sameDrawing: [.labelValue: .value],
            reading: { [model] in Self.usedFreeReading(model) })
    }

    /// The Page Activity reading: the top dot filled while pages were read in during the last
    /// interval, the bottom one while pages were written out. The value text is what
    /// VoiceOver reads, for example "Paging in, not paging out".
    static func pagesReading(_ model: MemoryModel) -> MenuBarReading {
        let rates = model.displayedPageRates
        let activity = rates.map { MenuBarActivity(top: $0.pageInsPerSecond > 0, bottom: $0.pageOutsPerSecond > 0) }
        return MenuBarReading(
            valueText: activity.map(spokenActivity), fraction: nil, warningValue: nil,
            activity: activity ?? MenuBarActivity(top: false, bottom: false))
    }

    /// What VoiceOver reads for paging `activity`.
    static func spokenActivity(_ activity: MenuBarActivity) -> String {
        switch (activity.top, activity.bottom) {
        case (true, true): String(localized: "Paging in and out", bundle: .module)
        case (true, false): String(localized: "Paging in, not paging out", bundle: .module)
        case (false, true): String(localized: "Paging out, not paging in", bundle: .module)
        case (false, false): String(localized: "Not paging", bundle: .module)
        }
    }

    /// The Used and Free reading: used memory over free memory, like Network's ↓ over ↑,
    /// each also as a fraction of physical memory for the Bar style.
    static func usedFreeReading(_ model: MemoryModel) -> MenuBarReading {
        let usage = model.displayedUsage
        let physical = usage.map { Double(max($0.physicalBytes, 1)) }
        func half(_ symbol: String, _ label: String.LocalizationValue, _ bytes: UInt64?) -> MenuBarPair.Half {
            MenuBarPair.Half(
                symbol: symbol, label: LocalizedStringResource(label, bundle: .memoryFeature),
                valueText: bytes.map(bytesText),
                fraction: bytes.flatMap { bytes in physical.map { Double(bytes) / $0 } })
        }
        let reserved = usage.map { reservedBytesTexts(physicalBytes: $0.physicalBytes) } ?? []
        let pair = MenuBarPair(
            top: half("square.fill", "Used", usage?.usedBytes), bottom: half("square", "Free", usage?.freeBytes),
            reservedValueTexts: reserved)
        return MenuBarReading(
            valueText: usage.map { bytesText($0.usedBytes) }, fraction: usage?.usedFraction,
            history: model.history.elements, historyRange: 0...1, warningValue: nil, pair: pair,
            reservedValueTexts: reserved)
    }

    /// Texts as wide as the widest amount of memory shown on a Mac with `physicalBytes`: all of
    /// it ("32 GB"), just under it with two decimals ("31.97 GB"), and "999.9 MB".
    static func reservedBytesTexts(physicalBytes: UInt64) -> [String] {
        let justUnder = UInt64(Double(physicalBytes) * 0.999)
        return [physicalBytes, justUnder, 1_048_471_552].map(bytesText)
    }

    private static func bytesText(_ bytes: UInt64) -> String {
        Formatters.bytes(Int64(clamping: bytes), style: .memory)
    }

    /// The menu bar reading for `model`: used memory and its history. The warning value is
    /// 1 at critical pressure, 0 at normal or warning, and `nil` when unknown or unavailable.
    static func menuBarReading(_ model: MemoryModel) -> MenuBarReading {
        let used = model.displayedUsage?.usedFraction
        let warningValue: Double? =
            used == nil ? nil : model.displayedPressure.map { $0 == .critical ? 1 : 0 }
        return MenuBarReading(
            valueText: used.map { Formatters.percent($0) }, fraction: used,
            history: model.history.elements, historyRange: 0...1, warningValue: warningValue,
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(
            MemoryDetailContainer(model: model, preferences: preferences, customization: dropdownCustomization))
    }

    /// The options: counting inactive memory as free, and the Top Processes tile's rows.
    public var settingsView: AnyView? { AnyView(MemorySettingsView(preferences: preferences)) }

    /// The options appear once, under the Memory item.
    public func settingsView(for itemID: String) -> AnyView? {
        itemID == Self.usedItemID ? settingsView : nil
    }

    /// "Open Activity Monitor".
    public var menuItems: [DropdownMenuItem] {
        let openActivityMonitor = DropdownMenuItem.openApplication(
            id: "activityMonitor", title: LocalizedStringResource("Open Activity Monitor", bundle: .memoryFeature),
            bundleIdentifier: Self.activityMonitorBundleID)
        return [openActivityMonitor]
    }

    /// The memory history chart: used memory on a fixed 0 to 100% axis.
    public var historyCharts: [HistoryChartSpec] {
        let used = HistoryLine(
            seriesKey: "memory.used", label: LocalizedStringResource("Used", bundle: .memoryFeature),
            color: GaugeColor.memoryUsed)
        let chart = HistoryChartSpec(
            id: "memory", title: Self.displayName, layout: .lines([used]), scale: .fixed(0...1),
            format: { Formatters.percent($0) })
        return [chart]
    }

    /// The used fraction once per sample; nothing while stopped, stale or unavailable.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let usage = model.usage,
            freshness.isFresh(model.sampleStamp)
        else { return [] }
        return [HistoryValue("memory.used", usage.usedFraction)]
    }

    /// Samples on every tick of `sampler`, starting right away.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        model.reset()
        subscription = sampler.subscribe { [weak model] in
            await model?.sample()
        }
        sampleNow()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Measures the next page rates from the next sample, not from the one before a pause.
    public func resetBaseline() {
        model.reset()
    }

    /// Starts collecting per-process footprints while the detail view is visible, unless the
    /// Top Processes tile is turned off.
    public func detailDidOpen() {
        openDetailCount += 1
        applyPreferences()
        sampleNow()
    }

    /// Stops collecting per-process footprints, which are only shown in the detail view.
    public func detailDidClose() {
        openDetailCount = max(openDetailCount - 1, 0)
        guard openDetailCount == 0 else { return }
        applyPreferences()
    }

    /// Copies the process options into the model: sample processes only while the
    /// detail view is open and the tile lists at least one.
    private func applyPreferences() {
        model.processLimit = preferences.topProcessCount
        model.processMemory = preferences.processMemory
        model.groupsProcesses = preferences.groupsProcesses
        model.countsInactiveAsFree = preferences.countsInactiveAsFree
        model.includeProcesses = isDetailOpen && preferences.topProcessCount > 0
    }

    /// Applies changed options; samples right away when used memory is now counted
    /// differently, or when the open dropdown now needs more or other process rows than the
    /// last sample gathered, so they change without waiting a tick.
    private func preferencesDidChange() {
        let wasSampling = model.includeProcesses
        let oldLimit = model.processLimit
        let oldMeasure = model.processMemory
        let wasGrouping = model.groupsProcesses
        let oldInactive = model.countsInactiveAsFree
        applyPreferences()
        let processesChanged =
            model.includeProcesses
            && (!wasSampling || model.processLimit > oldLimit || model.processMemory != oldMeasure
                || model.groupsProcesses != wasGrouping)
        if processesChanged || model.countsInactiveAsFree != oldInactive {
            sampleNow()
        }
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}

/// Reads the process count from the preferences, so the dropdown follows changes made while open.
private struct MemoryDetailContainer: View {
    let model: MemoryModel
    let preferences: MemoryPreferences
    let customization: DropdownCustomization?

    var body: some View {
        MemoryDetailView(
            model: model, topProcessCount: preferences.topProcessCount, processMemory: preferences.processMemory,
            customization: customization)
    }
}
