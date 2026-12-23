import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// How busy the graphics processor is.
public final class GPUMonitor: Feature {
    /// Stable identifier, `"gpu"`.
    public static let id: FeatureID = "gpu"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("GPU", bundle: .gpuFeature)
    /// Symbol shown in Settings.
    public static let symbolName = "gauge.gpu"
    /// Colour of its tile in Settings.
    public static let tint = Color.purple
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "How busy the graphics processor is.", bundle: .gpuFeature)

    /// The menu bar item's id and history key, unchanged since it was part of CPU.
    static let itemID = "cpu.gpu"
    /// Bundle identifier of the app "Open Activity Monitor" opens.
    static let activityMonitorBundleID = "com.apple.ActivityMonitor"
    /// How long after each unanswered read a GPU is asked again. A GPU that didn't answer at
    /// launch is found within about 20 minutes; a Mac without a readable one is then left alone.
    nonisolated static let retryDelays: [Duration] = [
        .seconds(5), .seconds(30), .seconds(60), .seconds(300), .seconds(900),
    ]

    /// The feature's observable state.
    let model: GPUModel
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private let customization: DropdownCustomization
    private let reader: any GPUReading
    /// Whether the GPU has reported statistics. Once it has, the answer stays, so the item
    /// doesn't come and go.
    private var found: Bool
    private let retryDelays: [Duration]
    private let wait: @Sendable (Duration) async -> Void
    /// Asks a GPU missing so far again; kept so it runs only once.
    private(set) var recheck: Task<Void, Never>?
    private var subscription: SamplerSubscription?
    private var freshness = HistoryFreshness()

    /// Creates the feature, reading the GPU from the system.
    public convenience init() {
        self.init(reader: SystemGPUReader(), settings: SettingsStore())
    }

    /// Creates the feature with a custom reader, for tests and previews.
    init(
        reader: any GPUReading, settings: SettingsStore, retryDelays: [Duration] = GPUMonitor.retryDelays,
        wait: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.reader = reader
        self.model = GPUModel(reader: reader)
        self.found = reader.read() != nil
        self.retryDelays = retryDelays
        self.wait = wait
        let customization = GPUDropdown.customization(settings: settings)
        self.customization = customization
        self.dropdownCustomization = customization
    }

    /// A Mac whose GPU reports no statistics has no GPU module.
    public var isAvailable: Bool { found }

    /// The "GPU" item, off by default.
    public var menuBarItems: [MenuBarItem] { found ? [item] : [] }

    /// Utilisation, for the modules that show a line about the GPU.
    public var relatedValue: String? { model.statistics.map { Formatters.percent($0.deviceUtilization) } }

    /// Asks a GPU missing so far again after each of the retry delays, and reports the items
    /// changed when it answers. An unavailable module is never started, so it can't use the
    /// sampler's ticks.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        guard !found, recheck == nil else { return }
        let reader = self.reader
        let wait = self.wait
        recheck = Task { [weak self, retryDelays] in
            for delay in retryDelays {
                await wait(delay)
                let answered = await Task.detached(priority: .utility) { reader.read() != nil }.value
                guard let self, !Task.isCancelled else { return }
                if answered {
                    self.found = true
                    onChange()
                    return
                }
            }
        }
    }

    private var item: MenuBarItem {
        MenuBarItem(
            id: Self.itemID, title: Self.displayName, caption: Self.displayName, summary: Self.summary,
            symbolName: Self.symbolName, tint: .purple, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .graph, .histogram, .ring, .bar],
            // A steady load still moves a few points between readings: off 5 points below.
            warningRule: WarningRule(
                comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                margin: 0.05),
            formatThreshold: { Formatters.percent($0) },
            reading: { [model] in Self.reading(model) })
    }

    /// The menu bar reading for `model`: utilisation, its history, and the fraction as the
    /// warning value.
    static func reading(_ model: GPUModel) -> MenuBarReading {
        let utilization = model.statistics?.deviceUtilization
        return MenuBarReading(
            valueText: utilization.map { Formatters.percent($0) }, fraction: utilization,
            history: model.history.elements, historyRange: 0...1, warningValue: utilization,
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The popover detail view.
    public var detailView: AnyView { AnyView(GPUDetailView(model: model, customization: customization)) }

    /// The GPU has no options of its own.
    public var settingsView: AnyView? { nil }

    /// "Open Activity Monitor".
    public var menuItems: [DropdownMenuItem] {
        let openActivityMonitor = DropdownMenuItem.openApplication(
            id: "activityMonitor", title: LocalizedStringResource("Open Activity Monitor", bundle: .gpuFeature),
            bundleIdentifier: Self.activityMonitorBundleID)
        return [openActivityMonitor]
    }

    /// The GPU history chart: utilisation on a fixed 0 to 100% axis.
    public var historyCharts: [HistoryChartSpec] {
        guard found else { return [] }
        let line = HistoryLine(
            seriesKey: Self.itemID, label: LocalizedStringResource("Utilization", bundle: .gpuFeature),
            color: GaugeColor.gpu)
        let chart = HistoryChartSpec(
            id: Self.itemID, title: Self.displayName, layout: .lines([line]), scale: .fixed(0...1),
            format: { Formatters.percent($0) })
        return [chart]
    }

    /// Utilisation once per sample; nothing while stopped or after a failed read.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, let utilization = model.statistics?.deviceUtilization,
            freshness.isFresh(model.sampleStamp)
        else { return [] }
        return [HistoryValue(Self.itemID, utilization)]
    }

    /// Samples on every tick of `sampler`, starting right away. Calling it again replaces
    /// the previous subscription.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe { [weak model] in await model?.sample() }
        sampleNow()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Fills the dropdown without waiting for the next tick.
    public func detailDidOpen() {
        sampleNow()
    }

    /// Nothing changes on close: the GPU is sampled alike with the dropdown open or closed.
    public func detailDidClose() {}

    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}
