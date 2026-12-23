import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// How full the startup disk is, plus disk activity and every mounted volume, which the
/// dropdown can eject, disconnect or mount.
///
/// Off by default. Laid out like ``CPUMonitor``'s module: `Reader/` turns `SystemKit`
/// readings into snapshots, `Model/` keeps observable state, `Views/` render it.
public final class DiskMonitor: Feature {
    /// Stable identifier, `"disk"`.
    public static let id: FeatureID = "disk"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Disk", bundle: .diskFeature)
    /// SF Symbol shown in Settings, `"internaldrive"`.
    public static let symbolName = "gauge.disk"
    /// Colour of its tile in Settings.
    public static let tint = Color.gray
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource("Startup disk space and mounted volumes.", bundle: .diskFeature)

    /// Bundle identifier of the app "Open Disk Utility" opens.
    static let diskUtilityBundleID = "com.apple.DiskUtility"
    /// Workspace notifications after which the volume list is re-read at once.
    private static let volumeNotifications = [
        NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
        NSWorkspace.didRenameVolumeNotification,
    ]

    /// The feature's observable state.
    let model: DiskModel
    /// Ejects, disconnects and mounts volumes for the dropdown's rows.
    let actions: DiskActions
    /// The options, shared by the dropdown and settings views.
    let preferences: DiskPreferences
    /// Where the chosen volumes' menu bar items are saved.
    let settings: SettingsStore
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown and, for the
    /// optional volume sections, in Options.
    public let dropdownCustomization: DropdownCustomization?
    /// The same customization, never nil.
    let dropdown: DropdownCustomization
    /// Which volumes have a menu bar item of their own.
    let choices: VolumeChoices
    private let notificationCenter: NotificationCenter
    /// Called when the menu bar items change on their own: a chosen volume comes or goes.
    var onItemsChange: (@MainActor () -> Void)?
    /// The names of the chosen volumes that are mounted, by UUID, as last reported.
    var presentVolumes: [String: String] = [:]
    private var subscription: SamplerSubscription?
    private var observers: [any NSObjectProtocol] = []
    private var freshness = HistoryFreshness()
    /// How many views show the detail, such as the dropdown and a preview of it; it is open
    /// while this is above 0.
    private var openDetailCount = 0

    /// Creates the feature. Pass a custom `reader` only in tests or previews.
    public convenience init(reader: any DiskReading = SystemDiskReader()) {
        self.init(
            reader: reader, volumeActions: SystemVolumeActions(),
            notificationCenter: NSWorkspace.shared.notificationCenter, settings: SettingsStore(),
            preferences: DiskPreferences())
    }

    /// Creates the feature, ejecting and mounting through `volumeActions` and observing mounts
    /// on `notificationCenter`, with its options in `preferences` and chosen volumes in `settings`.
    init(
        reader: any DiskReading, volumeActions: any VolumeActing, notificationCenter: NotificationCenter,
        settings: SettingsStore, preferences: DiskPreferences
    ) {
        let model = DiskModel(reader: reader)
        self.model = model
        self.actions = DiskActions(model: model, system: volumeActions)
        self.notificationCenter = notificationCenter
        self.settings = settings
        let dropdown = DiskDropdown.customization(settings: settings)
        self.dropdown = dropdown
        self.dropdownCustomization = dropdown
        self.preferences = preferences
        self.choices = VolumeChoices(settings: settings, preferences: preferences)
        applyPreferences()
        preferences.onChange = { [weak self] in self?.applyPreferences() }
        choices.onChange = { [weak self] in self?.choicesDidChange() }
        model.onVolumeList = { [weak self] in self?.volumesListed($0) }
        model.trackedVolumeIDs = Set(choices.chosenIDs)
        presentVolumes = presentChosenVolumes()
    }

    /// Copies the options into the model.
    private func applyPreferences() {
        model.countsPurgeableAsFree = preferences.countsPurgeableAsFree
    }

    /// Every Mac has a startup disk.
    public var isAvailable: Bool { true }

    /// The "Disk" item showing how full the startup volume is, Read and Write, and Disk
    /// Activity, all off by default, then one item per volume chosen in Options.
    public var menuBarItems: [MenuBarItem] {
        [startupItem, activityItem, activityDotsItem] + volumeItems
    }

    /// Reports chosen volumes mounting, unmounting or being renamed, and choices changing.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        onItemsChange = onChange
    }

    private var startupItem: MenuBarItem {
        MenuBarItem(
            id: "disk", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("How full the startup disk is.", bundle: .diskFeature),
            symbolName: Self.symbolName, tint: .gray, defaultEnabled: false,
            warningRule: Self.usedWarningRule,
            formatThreshold: { Formatters.percent($0) },
            reading: { [model, preferences] in Self.menuBarReading(model, shows: preferences.menuBarValue) })
    }

    /// The menu bar reading for `model`: the startup volume's, with its history.
    static func menuBarReading(_ model: DiskModel, shows value: DiskMenuBarValue = .used) -> MenuBarReading {
        reading(of: model.displayedStartupVolume, history: model.usedHistory.elements, shows: value)
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(DiskDetailContainer(model: model, actions: actions, preferences: preferences, customization: dropdown))
    }

    /// The options: purgeable space, activity and the dropdown's sections.
    public var settingsView: AnyView? { AnyView(DiskSettingsView(preferences: preferences, customization: dropdown)) }

    /// The options appear once, under the Disk item.
    public func settingsView(for itemID: String) -> AnyView? {
        itemID == "disk" ? settingsView : nil
    }

    /// "Open Disk Utility".
    public var menuItems: [DropdownMenuItem] {
        let openDiskUtility = DropdownMenuItem.openApplication(
            id: "diskUtility", title: LocalizedStringResource("Open Disk Utility", bundle: .diskFeature),
            bundleIdentifier: Self.diskUtilityBundleID)
        return [openDiskUtility]
    }

    /// The disk history chart: reads above the zero line, writes below. Volume fullness is never recorded.
    public var historyCharts: [HistoryChartSpec] {
        let read = HistoryLine(
            seriesKey: "disk.read", label: LocalizedStringResource("Read", bundle: .diskFeature),
            color: GaugeColor.diskRead)
        let write = HistoryLine(
            seriesKey: "disk.write", label: LocalizedStringResource("Write", bundle: .diskFeature),
            color: GaugeColor.diskWrite)
        let chart = HistoryChartSpec(
            id: "disk", title: Self.displayName, layout: .mirrored(up: read, down: write),
            scale: .peak(floor: DiskActivityTile.peakFloor), format: { Formatters.bytesPerSecond($0) })
        return [chart]
    }

    /// Read and write rates once per sample; nothing while stopped, stale, unavailable or still on the baseline.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.activityStatus == .ok, let rates = model.rates,
            freshness.isFresh(model.sampleStamp)
        else { return [] }
        return [
            HistoryValue("disk.read", rates.readBytesPerSecond),
            HistoryValue("disk.write", rates.writeBytesPerSecond),
        ]
    }

    /// Samples on every tick of `sampler`, starting right away from a fresh baseline, and
    /// re-reads the volume list whenever one mounts, unmounts or is renamed while the
    /// dropdown is open (while closed, the list is only marked stale). Calling it again
    /// replaces the previous subscription and observers.
    public func start(sampler: Sampler) {
        stop()
        model.reset()
        subscription = sampler.subscribe { [weak model] in
            await model?.sample()
        }
        observers = Self.volumeNotifications.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak model] _ in
                MainActor.assumeIsolated {
                    guard let model else { return }
                    model.volumesDidChange()
                    if model.readsFullList {
                        Task { await model.sample() }
                    }
                }
            }
        }
        sampleNow()
    }

    /// Stops sampling and observing mounts.
    public func stop() {
        subscription?.cancel()
        subscription = nil
        observers.forEach(notificationCenter.removeObserver)
        observers = []
    }

    /// Measures the next rates from the next sample, not from the one before a pause; the
    /// last rates stay until then.
    public func resetBaseline() {
        model.resetBaseline()
    }

    /// Reads the full volume list now, then every 30 seconds while the dropdown is open.
    public func detailDidOpen() {
        openDetailCount += 1
        model.isDetailOpen = true
        sampleNow()
    }

    /// Goes back to reading only the startup volume, every 30 seconds, and forgets the rows'
    /// questions and failures. An eject in progress goes on.
    public func detailDidClose() {
        openDetailCount = max(openDetailCount - 1, 0)
        guard openDetailCount == 0 else { return }
        model.isDetailOpen = false
        actions.detailDidClose()
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}

/// Reads the options, so the dropdown follows changes made while it is open.
private struct DiskDetailContainer: View {
    let model: DiskModel
    let actions: DiskActions
    let preferences: DiskPreferences
    let customization: DropdownCustomization

    var body: some View {
        DiskDetailView(
            model: model, actions: actions, activityMode: preferences.activityMode,
            sectionOptions: DiskDropdown.sectionOptions(customization), customization: customization)
    }
}
