import Foundation
import GaugeCore
import Observation

/// The Network dropdown's options, stored in `UserDefaults`.
///
/// Keys never change once shipped: `network.showWiFiName`, `network.showInactiveAdapters`,
/// `network.showPublicAddress`, `network.publicAddressService`, `network.rateInterface`,
/// `network.rateAllInterfaces`, `network.rateUnit`, `network.rateDecimals`,
/// `network.showBSDNames`, `network.graphLayout` and `network.groupsProcesses`.
/// Owned by the monitor, passed to the detail and settings views; the monitor reacts to
/// changes through ``onChange``.
@MainActor
@Observable
final class NetworkPreferences {
    private enum Key {
        static let showWiFiName = "network.showWiFiName"
        static let showInactiveAdapters = "network.showInactiveAdapters"
        static let showPublicAddress = "network.showPublicAddress"
        static let publicAddressService = "network.publicAddressService"
        static let rateInterface = "network.rateInterface"
        static let addsAllInterfaces = "network.rateAllInterfaces"
        static let rateUnit = "network.rateUnit"
        static let rateDecimals = "network.rateDecimals"
        static let showBSDNames = "network.showBSDNames"
        static let graphLayout = "network.graphLayout"
        static let groupsProcesses = "network.groupsProcesses"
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

    /// Whether the Interfaces tile lists adapters that aren't connected.
    var showInactiveAdapters: Bool {
        didSet {
            defaults.set(showInactiveAdapters, forKey: Key.showInactiveAdapters)
            onChange?()
        }
    }

    /// Whether the dropdown shows the public IPv4 and IPv6 addresses. Off by default: it is
    /// the only option that sends requests, to ``publicAddressService``, every 10 minutes and
    /// after a network change while it is on.
    var showPublicAddress: Bool {
        didSet {
            defaults.set(showPublicAddress, forKey: Key.showPublicAddress)
            onChange?()
        }
    }

    /// The service the public address is asked of: freeipapi.com by default. An unknown
    /// stored value reads as the default.
    var publicAddressService: PublicAddressService {
        didSet {
            defaults.set(publicAddressService.rawValue, forKey: Key.publicAddressService)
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

    /// Whether the Interfaces tile names adapters with their BSD name, "Wi-Fi (en0)". Off by default.
    var showBSDNames: Bool {
        didSet {
            defaults.set(showBSDNames, forKey: Key.showBSDNames)
            onChange?()
        }
    }

    /// How the dropdown's traffic graph draws upload: mirrored below download (the default) or over it.
    var graphLayout: TrafficGraphLayout {
        didSet {
            defaults.set(graphLayout.rawValue, forKey: Key.graphLayout)
            onChange?()
        }
    }

    /// Whether the Processes tile lists each app once, with its helpers added in. On by default.
    var groupsProcesses: Bool {
        didSet {
            defaults.set(groupsProcesses, forKey: Key.groupsProcesses)
            onChange?()
        }
    }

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
        self.publicAddressService =
            defaults.string(forKey: Key.publicAddressService).flatMap(PublicAddressService.init(rawValue:))
            ?? .freeIPAPI
        self.addsAllInterfaces = defaults.flag(forKey: Key.addsAllInterfaces, default: true)
        self.rateInterface = defaults.string(forKey: Key.rateInterface).flatMap { $0.isEmpty ? nil : $0 }
        self.rateUnit = defaults.string(forKey: Key.rateUnit).flatMap(RateUnit.init(rawValue:)) ?? .automatic
        let decimals = defaults.object(forKey: Key.rateDecimals) as? Int
        self.storedRateDecimals = decimals.flatMap { Self.decimalChoices.contains($0) ? $0 : nil }
        self.showBSDNames = defaults.flag(forKey: Key.showBSDNames, default: false)
        self.groupsProcesses = defaults.flag(forKey: Key.groupsProcesses, default: true)
        self.graphLayout =
            defaults.string(forKey: Key.graphLayout).flatMap(TrafficGraphLayout.init(rawValue:)) ?? .centred
    }
}

/// How the dropdown's traffic graph draws its two directions. Stored raw values never change.
enum TrafficGraphLayout: String, CaseIterable, Sendable {
    /// Download above a centre line, upload mirrored below it.
    case centred
    /// Both from the bottom, upload drawn over download.
    case overlaid
}
