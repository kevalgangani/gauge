import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit
import os

/// Network download and upload rates across Wi-Fi and Ethernet, plus each adapter's
/// address and the totals for this session.
///
/// Everything is read locally (`getifaddrs`, SystemConfiguration, CoreWLAN). The one
/// exception is opt-in: with "Show public IP address" on, the chosen service (freeipapi.com
/// by default, see ``PublicAddressService``) is asked for the public IPv4 and IPv6
/// addresses every 10 minutes and after a network change while the feature runs, and when
/// the dropdown opens (see ``PublicAddressRefresher`` and ``PublicAddressModel``).
public final class NetworkMonitor: Feature {
    /// Stable identifier, `"network"`.
    public static let id: FeatureID = "network"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Network", bundle: .networkFeature)
    /// SF Symbol shown in Settings, `"network"`.
    public static let symbolName = "gauge.network"

    /// System Settings' Network pane. A local URL scheme handled by the system, not a request.
    static let networkSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!
    /// System Settings' bundle identifier, the fallback when the pane URL doesn't open.
    static let systemSettingsBundleID = "com.apple.systempreferences"

    /// The feature's observable state.
    let model: NetworkModel
    /// The dropdown's options, shared by the detail and settings views.
    let preferences: NetworkPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private let locationAccess: any LocationAccess
    /// The public-address lookups, made only while the option is on.
    let publicAddresses: PublicAddressModel
    /// Keeps the public address current while the feature runs with the option on.
    let refresher: PublicAddressRefresher
    /// Makes the client for a service; tests answer with a fake.
    let makeProvider: @MainActor (PublicAddressService) -> any PublicAddressProviding
    /// The service as last seen, so switching services is noticed.
    var usedService: PublicAddressService
    /// The routing state and its changes, watched while the feature runs.
    let localNetwork: LocalNetworkModel
    /// The busiest processes, sampled only while the dropdown is open.
    let processes: NetworkProcessModel
    /// Whether the dropdown is open.
    var isDetailOpen = false
    /// Whether monitoring is paused: nothing is looked up or watched until it resumes.
    var isPaused = false
    /// The public address option as last seen.
    var showedPublicAddress: Bool
    var subscription: SamplerSubscription?
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()
    /// The Wi-Fi name option as last seen, so a change to it (not to another option) is noticed.
    private var showedWiFiName: Bool
    private let logger = Log.logger(category: "network")

    /// Creates the feature. Pass a custom `reader` or `publicAddress` (answering for every
    /// service) only in tests or previews; `nil` asks the service chosen in Settings.
    public convenience init(
        reader: any NetworkReading = SystemNetworkReader(), publicAddress: (any PublicAddressProviding)? = nil
    ) {
        self.init(
            reader: reader, preferences: NetworkPreferences(), locationAccess: SystemLocationAccess(),
            publicAddress: publicAddress)
    }

    /// Creates the feature with its options, Location access and public-address seam injected.
    init(
        reader: any NetworkReading, preferences: NetworkPreferences, locationAccess: any LocationAccess,
        publicAddress: (any PublicAddressProviding)?,
        changeWatcher: any NetworkChangeWatching = NetworkChangeWatcher(),
        configurationReader: any NetworkConfigurationReading = SystemNetworkConfigurationReader(),
        scheduler: any RefreshScheduling = TaskRefreshScheduler(),
        processReader: any NetworkProcessReading = SystemNetworkProcessReader(),
        settings: SettingsStore = SettingsStore()
    ) {
        self.model = NetworkModel(reader: reader)
        self.dropdownCustomization = NetworkDropdown.customization(settings: settings)
        self.processes = NetworkProcessModel(reader: processReader)
        let events = NetworkEvents()
        self.localNetwork = LocalNetworkModel(watcher: changeWatcher, reader: configurationReader, events: events)
        self.preferences = preferences
        self.locationAccess = locationAccess
        let makeProvider: @MainActor (PublicAddressService) -> any PublicAddressProviding = { service in
            publicAddress ?? service.makeProvider()
        }
        self.makeProvider = makeProvider
        self.usedService = preferences.publicAddressService
        let publicAddresses = PublicAddressModel(
            provider: makeProvider(preferences.publicAddressService), now: { [scheduler] in scheduler.now })
        self.publicAddresses = publicAddresses
        self.refresher = PublicAddressRefresher(model: publicAddresses, scheduler: scheduler, events: events)
        self.showedWiFiName = preferences.showWiFiName
        self.showedPublicAddress = preferences.showPublicAddress
        processes.groupsProcesses = preferences.groupsProcesses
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

    /// The options: how rates are counted and written, the adapters listed, the Wi-Fi name
    /// (with a note when Location is off), and the public address and its service.
    public var settingsView: AnyView? {
        AnyView(
            Group {
                NetworkRateSettingsView(preferences: preferences, ports: model.latest?.ports ?? [])
                NetworkSettingsView(preferences: preferences, locationAccess: locationAccess)
            })
    }

    /// The options appear once, under the Network item.
    public func settingsView(for itemID: String) -> AnyView? {
        itemID == "network" ? settingsView : nil
    }

    /// "Open Network Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "networkSettings",
            title: LocalizedStringResource("Open Network Settings", bundle: .networkFeature)
        ) { [logger] in
            Self.openNetworkSettings(logger: logger)
        }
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

    /// One chart: download above the zero line and upload mirrored below it, as in the
    /// dropdown's graph and the approved hover popover.
    public var historyCharts: [HistoryChartSpec] {
        let upload = HistoryLine(
            seriesKey: Self.uploadSeriesKey, label: LocalizedStringResource("Upload", bundle: .networkFeature),
            color: GaugeColor.upload)
        let download = HistoryLine(
            seriesKey: Self.downloadSeriesKey, label: LocalizedStringResource("Download", bundle: .networkFeature),
            color: GaugeColor.download)
        let chart = HistoryChartSpec(
            id: "network", title: Self.displayName, layout: .mirrored(up: download, down: upload),
            scale: .peak(floor: NetworkModel.chartFloor), format: { RateFormat.rate($0) })
        return [chart]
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

    /// Stops sampling and watching for network changes.
    public func stop() {
        subscription?.cancel()
        subscription = nil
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
        model.includeWiFi = true
        isDetailOpen = true
        processes.open()
        sampleNow()
        if preferences.showPublicAddress {
            publicAddresses.open(network: model.latest.map(NetworkIdentity.init))
        }
    }

    /// Stops reading Wi-Fi state and processes, which are only shown in the detail view.
    public func detailDidClose() {
        model.includeWiFi = false
        isDetailOpen = false
        processes.close()
        publicAddresses.close()
    }

    /// Applies changed options. Asks for Location permission, the only path that does, when
    /// the user has just turned on the Wi-Fi name and the app isn't yet allowed to read it.
    private func preferencesDidChange() {
        processes.groupsProcesses = preferences.groupsProcesses
        publicAddressOptionDidChange()
        publicAddressServiceDidChange()
        let turnedOn = preferences.showWiFiName && !showedWiFiName
        showedWiFiName = preferences.showWiFiName
        guard turnedOn, !locationAccess.isAuthorized else { return }
        locationAccess.requestAccess()
    }

    /// Opens the Network pane, or System Settings itself when the pane URL is refused.
    private static func openNetworkSettings(logger: Logger) {
        let workspace = NSWorkspace.shared
        guard !workspace.open(networkSettingsURL) else { return }
        logger.error("Couldn't open the Network settings pane; opening System Settings")
        guard let app = workspace.urlForApplication(withBundleIdentifier: systemSettingsBundleID) else {
            logger.error("App not found: \(systemSettingsBundleID, privacy: .public)")
            return
        }
        workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                logger.error("Couldn't open System Settings: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }
}
