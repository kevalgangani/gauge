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

    /// The startup volume's item id.
    static let startupItemID = "disk"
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
    /// The dropdown's sections, colours and apps row, edited on the Dropdown tab.
    public let dropdownCustomization: DropdownCustomization?
    /// The same customization, never nil.
    let dropdown: DropdownCustomization
    /// The volumes known, and which are shown.
    let choices: VolumeChoices
    private let notificationCenter: NotificationCenter
    /// Called when the menu bar items change on their own: a volume comes, goes or is renamed,
    /// or another one is shown.
    var onItemsChange: (@MainActor () -> Void)?
    /// What the volume items were made of, as last reported.
    var reportedItems: VolumeItemsState?
    private var subscription: SamplerSubscription?
    private var observers: [any NSObjectProtocol] = []
    private var freshness = HistoryFreshness()
    private var openDetails = DetailOpenCount()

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
        settings: SettingsStore, preferences: DiskPreferences, patience: Duration = .seconds(1)
    ) {
        let model = DiskModel(reader: reader, patience: patience)
        self.model = model
        self.actions = DiskActions(model: model, system: volumeActions)
        self.notificationCenter = notificationCenter
        self.settings = settings
        let dropdown = DiskDropdown.customization(settings: settings, model: model)
        self.dropdown = dropdown
        self.dropdownCustomization = dropdown
        self.preferences = preferences
        self.choices = VolumeChoices(settings: settings, preferences: preferences)
        applyPreferences()
        preferences.onChange = { [weak self] in self?.applyPreferences() }
        model.onVolumeList = { [weak self] in self?.volumesListed($0) }
        model.trackedVolumeIDs = Set(choices.watchedIDs)
        reportedItems = volumeItemsState()
    }

    /// Copies the options into the model.
    private func applyPreferences() {
        model.countsPurgeableAsFree = preferences.countsPurgeableAsFree
    }

    /// Every Mac has a startup disk.
    public var isAvailable: Bool { true }

    /// The "Disk" item showing how full the startup volume is, Read and Write, and Disk
    /// Activity, then one item per known volume, all off by default.
    public var menuBarItems: [MenuBarItem] {
        [startupItem, activityItem, activityDotsItem] + volumeItems
    }

    /// Reports volumes mounting, unmounting or being renamed, and which are shown changing.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        onItemsChange = onChange
    }

    private var startupItem: MenuBarItem {
        MenuBarItem(
            id: Self.startupItemID, title: Self.displayName, caption: Self.displayName,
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
        AnyView(DiskDetailView(model: model, actions: actions, preferences: preferences, customization: dropdown))
    }

    /// Every option has its place in ``settingsRows(in:)``.
    public var settingsView: AnyView? { nil }

    /// What disks show and purgeable space in the options of the Disk item and of each volume in
    /// the menu bar, since they hold for every disk, and how activity is shown among the
    /// dropdown's contents.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        switch group {
        case .itemOptions(let itemID) where hasOptions(itemID):
            AnyView(DiskItemOptions(preferences: preferences, model: model))
        case .dropdownContents: AnyView(DiskActivityOptions(preferences: preferences))
        default: nil
        }
    }

    /// A volume that isn't in the menu bar has none, or Settings would show a group of the same
    /// options for every volume known.
    private func hasOptions(_ itemID: String) -> Bool {
        itemID == Self.startupItemID
            || (VolumeChoices.uuid(fromItemID: itemID) != nil && settings.isEnabled(itemID: itemID, default: false))
    }

    /// "Open Disk Utility".
    public var menuItems: [DropdownMenuItem] {
        let openDiskUtility = DropdownMenuItem.openApplication(
            id: "diskUtility", title: LocalizedStringResource("Open Disk Utility", bundle: .diskFeature),
            bundleIdentifier: Self.diskUtilityBundleID)
        return [openDiskUtility]
    }

    /// The disk history chart: reads above the zero line, writes below. Volume fullness is never recorded.
    public var historyCharts: [HistoryChartSpec] { [Self.activityChart] }

    /// The activity graph, live and recorded.
    static var activityChart: HistoryChartSpec {
        let read = HistoryLine(
            seriesKey: "disk.read", label: LocalizedStringResource("Read", bundle: .diskFeature),
            color: GaugeColor.diskRead, wellID: DiskDropdown.read.id)
        let write = HistoryLine(
            seriesKey: "disk.write", label: LocalizedStringResource("Write", bundle: .diskFeature),
            color: GaugeColor.diskWrite, wellID: DiskDropdown.write.id)
        return HistoryChartSpec(
            id: "disk", title: displayName, layout: .mirrored(up: read, down: write),
            scale: .peak(floor: DiskActivity.peakFloor), format: { Formatters.bytesPerSecond($0) })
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

    /// Samples on every tick of `sampler`, starting right away from a fresh baseline with the
    /// volume list, and lists the volumes again whenever one mounts, unmounts or is renamed,
    /// since each is a menu bar item. Calling it again replaces the previous subscription and
    /// observers.
    public func start(sampler: Sampler) {
        stop()
        model.reset()
        model.listVolumesOnNextSample()
        subscription = sampler.subscribe { [weak self] in
            await self?.tick()
        }
        observers = Self.volumeNotifications.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.volumesDidChange() }
            }
        }
        sampleNow()
    }

    /// One tick of the sampler: the rates, then the volumes on their own, so neither the menu bar
    /// nor the modules sampled after this one wait for a disk.
    func tick() async {
        model.trackedVolumeIDs = Set(choices.watchedIDs)
        await model.sampleActivity()
        model.recordHistories()
        Task { [weak self, model] in
            await model.readVolumesIfDue()
            self?.reportItemChanges()
        }
        reportItemChanges()
    }

    /// A sample that waits for the volumes, then reports items that changed. The app saves a
    /// newly added item without telling the feature, so this is where it is noticed.
    func sample() async {
        model.trackedVolumeIDs = Set(choices.watchedIDs)
        await model.sample()
        reportItemChanges()
    }

    private func volumesDidChange() {
        model.volumesDidChange()
        model.listVolumesOnNextSample()
        Task { [weak self, model] in
            if model.isDetailOpen { await self?.sample() } else { await model.listVolumes(measuringAll: false) }
        }
    }

    /// Stops sampling and observing mounts.
    public func stop() {
        subscription?.cancel()
        subscription = nil
        observers.forEach(notificationCenter.removeObserver)
        observers = []
        // The last disk item may just have been removed. Later, since the app is stopping the
        // feature from the middle of its own reload.
        Task { [weak self] in self?.reportItemChanges() }
    }

    /// Measures the next rates from the next sample, not from the one before a pause; the
    /// last rates stay until then.
    public func resetBaseline() {
        model.resetBaseline()
    }

    /// Reads the full volume list now, then every 30 seconds while the dropdown is open.
    public func detailDidOpen() {
        openDetails.open()
        model.isDetailOpen = true
        sampleNow()
    }

    /// Goes back to reading only the startup volume, every 30 seconds, and forgets the rows'
    /// questions and failures. An eject in progress goes on.
    public func detailDidClose() {
        guard openDetails.close() else { return }
        model.isDetailOpen = false
        actions.detailDidClose()
    }

    /// Combined's summary is the overview, which the startup volume and the rates fill: the
    /// other volumes aren't listed for it.
    public func summaryDidOpen() {
        sampleNow()
    }

    /// Nothing went on for it.
    public func summaryDidClose() {}

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [weak self] in await self?.sample() }
    }
}
