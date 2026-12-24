import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Network download and upload rates across Wi-Fi and Ethernet, plus each adapter's
/// address and the totals for this session.
///
/// Everything is read locally (`getifaddrs`, SystemConfiguration, CoreWLAN). The one
/// exception is opt-in: with "Show public IP address" on, geojs.io (``GeoJSClient``) is asked
/// for the public address every 10 minutes and after a network change while the feature
/// runs, and when the dropdown opens (see ``PublicAddressRefresher`` and ``PublicAddressModel``).
public final class NetworkMonitor: SamplingFeature {
    /// Stable identifier, `"network"`.
    public static let id: FeatureID = "network"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Network", bundle: .networkFeature)
    /// SF Symbol shown in Settings, `"network"`.
    public static let symbolName = "gauge.network"
    /// Colour of its tile in Settings.
    public static let tint = Color.indigo
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource("Upload and download speeds.", bundle: .networkFeature)

    /// The feature's observable state.
    let model: NetworkModel
    /// The options, shared by the dropdown and the Settings rows.
    let preferences: NetworkPreferences
    /// The dropdown's sections, colours and apps row, edited on the Dropdown tab.
    public let dropdownCustomization: DropdownCustomization?
    private let locationAccess: any LocationAccess
    /// The public-address lookups, made only while the option is on.
    let publicAddresses: PublicAddressModel
    /// Keeps the public address current while the feature runs with the option on.
    let refresher: PublicAddressRefresher
    /// The routing state and its changes, watched while the feature runs.
    let localNetwork: LocalNetworkModel
    /// The busiest processes, sampled only while the dropdown is open.
    let processes: NetworkProcessModel
    /// Whether the dropdown, or its picture in Settings, is open.
    var isDetailOpen: Bool { processes.reading.isShown }
    /// Whether monitoring is paused: nothing is looked up or watched until it resumes.
    var isPaused = false
    /// The public address option as last seen.
    var showedPublicAddress: Bool
    var subscription: SamplerSubscription?
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()
    /// The Wi-Fi name option as last seen, so a change to it (not to another option) is noticed.
    private var showedWiFiName: Bool

    /// Creates the feature. Pass a custom `reader` or `publicAddress` only in tests or
    /// previews; `nil` asks geojs.io.
    public convenience init(
        reader: any NetworkReading = SystemNetworkReader(), publicAddress: (any PublicAddressProviding)? = nil
    ) {
        self.init(
            reader: reader, preferences: NetworkPreferences(), locationAccess: SystemLocationAccess(),
            publicAddress: publicAddress ?? SingleRequestPublicAddress(service: GeoJSClient()))
    }

    /// Creates the feature with its options, Location access and public-address seam injected. The service
    /// has no default, so that no test asks the real one by leaving it out.
    init(
        reader: any NetworkReading, preferences: NetworkPreferences, locationAccess: any LocationAccess,
        publicAddress: any PublicAddressProviding,
        changeWatcher: any NetworkChangeWatching = NetworkChangeWatcher(),
        configurationReader: any NetworkConfigurationReading = SystemNetworkConfigurationReader(),
        scheduler: any RefreshScheduling = TaskRefreshScheduler(),
        processReader: any NetworkProcessReading = SystemNetworkProcessReader(),
        settings: SettingsStore = SettingsStore()
    ) {
        self.model = NetworkModel(reader: reader)
        self.dropdownCustomization = NetworkDropdown.customization(settings: settings, preferences: preferences)
        self.processes = NetworkProcessModel(reader: processReader)
        let events = NetworkEvents()
        self.localNetwork = LocalNetworkModel(watcher: changeWatcher, reader: configurationReader, events: events)
        self.preferences = preferences
        self.locationAccess = locationAccess
        let publicAddresses = PublicAddressModel(
            provider: publicAddress, now: { [scheduler] in scheduler.now })
        self.publicAddresses = publicAddresses
        self.refresher = PublicAddressRefresher(model: publicAddresses, scheduler: scheduler, events: events)
        self.showedWiFiName = preferences.showWiFiName
        self.showedPublicAddress = preferences.showPublicAddress
        processes.groupsProcesses = preferences.processes.groupsProcesses
        preferences.onChange = { [weak self] in
            self?.preferencesDidChange()
        }
        model.onSnapshot = { [weak self] snapshot in
            self?.snapshotDidArrive(snapshot)
        }
        model.countedInterface = { [preferences, localNetwork] in
            guard !preferences.addsAllInterfaces else { return nil }
            return preferences.rateInterface ?? localNetwork.configuration?.primaryInterface
        }
        // Location is asked about only while the Wi-Fi name is on.
        localNetwork.isWiFiNameReadable = { [preferences, locationAccess] in
            preferences.showWiFiName && locationAccess.isAuthorized
        }
    }

    /// Interface counters exist on every supported Mac.
    public var isAvailable: Bool { true }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(
            NetworkDetailView(
                model: model, preferences: preferences, publicAddresses: publicAddresses, localNetwork: localNetwork,
                processes: processes, customization: dropdownCustomization))
    }

    /// Speeds and addresses, on the Options tab.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        guard tab == .options else { return nil }
        return AnyView(
            NetworkOptionsView(
                preferences: preferences, locationAccess: locationAccess, ports: model.ports))
    }

    /// The graph's look, the process list's grouping and the adapters listed, in the
    /// dropdown's contents.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        group == .dropdownContents ? AnyView(NetworkContentsRows(preferences: preferences)) : nil
    }

    /// "Open Network Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "networkSettings",
            title: LocalizedStringResource("Open Network Settings", bundle: .networkFeature),
            symbolName: "wifi"
        ) { SystemSettingsPage.network.open() }
        return [openSettings]
    }

    /// The upload and download rates of a sample not reported yet; [] while stopped or stale.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let usage = model.usage,
            historyFreshness.isFresh(model.sampleStamp)
        else { return [] }
        return [
            HistoryValue(Self.uploadSeriesKey, usage.upload),
            HistoryValue(Self.downloadSeriesKey, usage.download),
        ]
    }

    /// The stored series of the upload rate, bytes per second.
    static let uploadSeriesKey = "network.upload"
    /// The stored series of the download rate, bytes per second.
    static let downloadSeriesKey = "network.download"

    /// The traffic chart, the same one the dropdown's graph draws.
    public var historyCharts: [HistoryChartSpec] {
        [NetworkDropdown.chart(layout: preferences.graphLayout, options: preferences.rateFormat)]
    }

    /// Samples on every tick of `sampler`, starting right away from a fresh baseline.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        model.reset()
        subscription = sampler.subscribe { [weak model] in
            await model?.sample()
        }
        localNetwork.start()
        updateRefresher()
        sampleNow()
    }

    /// Stops sampling and watching for network changes, and forgets the last readings.
    public func stop() {
        subscription?.cancel()
        subscription = nil
        model.clear()
        localNetwork.stop()
        refresher.setActive(false)
    }

    /// Paused, stops the public-address refresher, the routing watcher and an open
    /// dropdown's process sampling; resumed, starts them again, keeping the public address,
    /// its country and the routing state from before.
    public func setPaused(_ paused: Bool) {
        isPaused = paused
        refresher.setPaused(paused)
        localNetwork.setPaused(paused)
        if paused {
            processes.close()
        } else if isDetailOpen {
            processes.open()
        }
    }

    /// Measures the next rates from the next sample, not from the one before the pause.
    public func resetBaseline() {
        model.reset()
    }

    /// Reads Wi-Fi state and the busiest processes while the detail view is visible, samples
    /// at once and, with the option on, looks up the public addresses not yet cached for
    /// this network.
    public func detailDidOpen() {
        processes.reading.openDetail()
        openedDetail()
    }

    /// Reads the processes once for the picture in Settings.
    public func previewDidOpen() {
        processes.reading.openPreview()
        openedDetail()
    }

    private func openedDetail() {
        model.includeWiFi = true
        processes.open()
        sampleNow()
        if preferences.showPublicAddress {
            publicAddresses.open(network: model.latest.map(NetworkIdentity.init))
        }
    }

    /// Stops reading processes and Wi-Fi state, which are only shown in the detail view.
    public func detailDidClose() {
        guard processes.reading.closeDetail() else { return }
        closedDetail()
    }

    /// The picture in Settings is gone.
    public func previewDidClose() {
        guard processes.reading.closePreview() else { return }
        closedDetail()
    }

    private func closedDetail() {
        guard !isDetailOpen else {
            if !isPaused { processes.open() }
            return
        }
        model.includeWiFi = false
        processes.close()
        publicAddresses.close()
    }

    /// Applies changed options. Asks for Location permission, the only path that does, when
    /// the user has just turned on the Wi-Fi name and the app isn't yet allowed to read it.
    private func preferencesDidChange() {
        if processes.groupsProcesses != preferences.processes.groupsProcesses {
            processes.groupsProcesses = preferences.processes.groupsProcesses
            processes.reading.readAgain()
            if isDetailOpen && !isPaused { processes.open() }
        }
        publicAddressOptionDidChange()
        let turnedOn = preferences.showWiFiName && !showedWiFiName
        showedWiFiName = preferences.showWiFiName
        guard turnedOn, !locationAccess.isAuthorized else { return }
        locationAccess.requestAccess()
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    public func sampleNow() {
        Task { [model] in await model.sample() }
    }
}
