import Foundation
import GaugeCore
import Observation

/// What "Count speed on" offers. 1.7.0 saved it as two options, and both keys stay.
enum SpeedScope: Hashable, Sendable {
    /// Every Wi-Fi and Ethernet adapter added up.
    case all
    /// The adapter the Mac routes through.
    case automatic
    /// One adapter, by BSD name.
    case adapter(String)
}

/// The Network module's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `network.showWiFiName`, `network.showInactiveAdapters`,
/// `network.showPublicAddress`, `network.rateInterface`,
/// `network.rateAllInterfaces`, `network.rateUnit`, `network.rateDecimals`,
/// `network.graphLayout` and `network.groupsProcesses`. 1.7.0 also saved `network.showBSDNames`;
/// the names are always shown now, and the saved value is left alone.
/// Owned by the monitor, passed to the dropdown and the Settings rows; the monitor reacts to
/// changes through ``onChange``.
@MainActor
@Observable
final class NetworkPreferences {
    private enum Key {
        static let showWiFiName = "network.showWiFiName"
        static let showInactiveAdapters = "network.showInactiveAdapters"
        static let showPublicAddress = "network.showPublicAddress"
        static let rateInterface = "network.rateInterface"
        static let addsAllInterfaces = "network.rateAllInterfaces"
        static let rateUnit = "network.rateUnit"
        static let rateDecimals = "network.rateDecimals"
        static let graphLayout = "network.graphLayout"
    }

    /// The decimal places the Decimal places picker offers.
    static let decimalChoices = [0, 1, 2]

    /// Whether the dropdown shows the Wi-Fi network name. Off by default: turning it on is
    /// the only thing that asks for Location permission, which macOS requires to reveal it.
    var showWiFiName: Bool {
        didSet {
            defaults.set(showWiFiName, forKey: Key.showWiFiName)
            onChange?()
        }
    }

    /// Whether the Interfaces section lists adapters that aren't connected.
    var showInactiveAdapters: Bool {
        didSet {
            defaults.set(showInactiveAdapters, forKey: Key.showInactiveAdapters)
            onChange?()
        }
    }

    /// Whether the dropdown shows the public IPv4 and IPv6 addresses. Off by default: it is
    /// the only option that sends requests, to geojs.io, every 10 minutes and
    /// after a network change while it is on.
    var showPublicAddress: Bool {
        didSet {
            defaults.set(showPublicAddress, forKey: Key.showPublicAddress)
            onChange?()
        }
    }

    /// Whether the rates add up every Wi-Fi and Ethernet adapter, as Gauge always has. Off,
    /// they count only ``rateInterface``.
    var addsAllInterfaces: Bool {
        didSet {
            defaults.set(addsAllInterfaces, forKey: Key.addsAllInterfaces)
            onChange?()
        }
    }

    /// The adapter the rates count when ``addsAllInterfaces`` is off, by BSD name; `nil`
    /// for Automatic, the adapter the Mac routes through.
    var rateInterface: String? {
        didSet {
            defaults.set(rateInterface ?? "", forKey: Key.rateInterface)
            onChange?()
        }
    }

    /// ``addsAllInterfaces`` and ``rateInterface`` as the one choice Settings offers. Adding
    /// all up keeps the chosen adapter saved, as in 1.7.0.
    var speedScope: SpeedScope {
        get {
            guard !addsAllInterfaces else { return .all }
            return rateInterface.map(SpeedScope.adapter) ?? .automatic
        }
        set {
            // The adapter first, so no sample in between counts an adapter nobody chose.
            switch newValue {
            case .all: break
            case .automatic: rateInterface = nil
            case .adapter(let name): rateInterface = name
            }
            addsAllInterfaces = newValue == .all
        }
    }

    /// The unit rates are shown in; Automatic by default.
    var rateUnit: RateUnit {
        didSet {
            defaults.set(rateUnit.rawValue, forKey: Key.rateUnit)
            onChange?()
        }
    }

    /// Decimal places in rates, one of ``decimalChoices``; `nil` (Automatic, the default)
    /// picks them per rate. Other values are ignored.
    var rateDecimals: Int? {
        get { storedRateDecimals }
        set {
            guard newValue.map(Self.decimalChoices.contains) ?? true else { return }
            storedRateDecimals = newValue
            defaults.set(newValue ?? -1, forKey: Key.rateDecimals)
            onChange?()
        }
    }

    /// The format rates are written in.
    var rateFormat: RateFormatOptions { RateFormatOptions(unit: rateUnit, decimals: rateDecimals) }

    /// How the dropdown's traffic graph draws upload: mirrored below download (the default) or over it.
    var graphLayout: TrafficGraphLayout {
        didSet {
            defaults.set(graphLayout.rawValue, forKey: Key.graphLayout)
            onChange?()
        }
    }

    /// Whether the process list groups helpers into their app (`network.groupsProcesses`).
    let processes: ProcessListPreferences

    /// Backing storage, so ``rateDecimals`` validates before anything is stored.
    private var storedRateDecimals: Int?

    /// Called after every stored change, once the new value is readable.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    /// Loads the options from `defaults`, falling back to the defaults for missing values.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.showWiFiName = defaults.flag(forKey: Key.showWiFiName, default: false)
        self.showInactiveAdapters = defaults.flag(forKey: Key.showInactiveAdapters, default: true)
        self.showPublicAddress = defaults.flag(forKey: Key.showPublicAddress, default: false)
        self.addsAllInterfaces = defaults.flag(forKey: Key.addsAllInterfaces, default: true)
        self.rateInterface = defaults.string(forKey: Key.rateInterface).flatMap { $0.isEmpty ? nil : $0 }
        self.rateUnit = defaults.string(forKey: Key.rateUnit).flatMap(RateUnit.init(rawValue:)) ?? .automatic
        let decimals = defaults.object(forKey: Key.rateDecimals) as? Int
        self.storedRateDecimals = decimals.flatMap { Self.decimalChoices.contains($0) ? $0 : nil }
        self.processes = ProcessListPreferences(prefix: NetworkMonitor.id.rawValue, defaults: defaults)
        self.graphLayout =
            defaults.string(forKey: Key.graphLayout).flatMap(TrafficGraphLayout.init(rawValue:)) ?? .centred
        processes.onChange = { [weak self] in self?.onChange?() }
    }
}

/// How the dropdown's traffic graph draws its two directions. Stored raw values never change.
enum TrafficGraphLayout: String, CaseIterable, Sendable {
    /// Download above a centre line, upload mirrored below it.
    case centred
    /// Both from the bottom, upload drawn over download.
    case overlaid
}
