import GaugeCore
import GaugeUI
import SwiftUI

/// The Battery dropdown: charge, a charge history graph, the Health and Power tiles
/// (UI spec §5.2), the apps using the most energy, and the connected Bluetooth devices, built
/// from the shared GaugeUI parts in the same structure as CPU's.
struct BatteryDetailView: View {
    /// The tiles the dropdown can show, top to bottom by default.
    enum TileKind: String, Equatable {
        case history = "graph"
        case health, power, energy, devices, apps
    }

    let model: BatteryModel
    /// The apps using the most energy; nil in previews without them.
    let energy: EnergyModel?
    /// Connected Bluetooth devices; nil in previews without them.
    let deviceModel: DeviceBatteryModel?
    /// The user's temperature unit, read on every render so a change shows at once.
    let temperatureUnit: @MainActor () -> TemperatureUnit
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    let customization: DropdownCustomization?

    init(
        model: BatteryModel, energy: EnergyModel? = nil, devices: DeviceBatteryModel? = nil,
        temperatureUnit: @escaping @MainActor () -> TemperatureUnit, customization: DropdownCustomization? = nil
    ) {
        self.model = model
        self.energy = energy
        self.deviceModel = devices
        self.temperatureUnit = temperatureUnit
        self.customization = customization
    }

    private var palette: DropdownPalette { customization?.palette ?? DropdownPalette() }

    private var snapshot: BatterySnapshot? { model.displayedSnapshot }
    /// Loading until the first read; unavailable only on a failed read.
    private var loadState: LoadState { LoadState(status: model.status, hasData: snapshot != nil) }

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: BatteryMonitor.displayName,
                context: snapshot.map { BatteryText.context(state: $0.state, minutes: $0.minutesRemaining) },
                value: snapshot.map { Formatters.percent($0.charge) }, unit: nil,
                isLoading: loadState == .loading)
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        showsEnergy: showsEnergy, hasDevices: !devices.isEmpty,
                        hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? BatteryDropdown.sections.map(\.id)),
                    isSummary: isSummary),
                id: \.self
            ) { tile in
                switch tile {
                case .history:
                    historyTile
                case .health:
                    BatteryHealthTile(
                        snapshot: snapshot, maximumCapacity: model.displayedMaximumCapacity, loadState: loadState)
                case .power:
                    BatteryPowerTile(
                        snapshot: snapshot, systemWatts: model.displayedSystemWatts, loadState: loadState,
                        temperatureUnit: temperatureUnit())
                case .energy:
                    BatteryEnergyTile(rows: energy?.rows ?? [], loadState: energy?.loadState ?? .loading)
                case .devices:
                    BatteryDevicesTile(devices: devices)
                case .apps:
                    DropdownAppsTile(bundleIDs: customization?.apps ?? [])
                }
            }
        }
        .environment(\.dropdownPalette, palette)
    }

    /// The tiles to show, in the shown sections' `order`: the graph, Health and Power
    /// always, Energy Use when `showsEnergy`, Devices when `hasDevices`, the apps row when
    /// `hasApps`.
    static func visibleTiles(
        showsEnergy: Bool, hasDevices: Bool, hasApps: Bool, order: [String]
    ) -> [TileKind] {
        order.compactMap(TileKind.init(rawValue:)).filter { kind in
            switch kind {
            case .energy: showsEnergy
            case .devices: hasDevices
            case .apps: hasApps
            default: true
            }
        }
    }

    /// Whether the Energy Use tile lists any rows; its row count set to None hides it.
    var showsEnergy: Bool { (energy?.limit ?? 0) > 0 }

    /// The connected devices the Devices tile lists; the tile is hidden when there are none.
    var devices: [DeviceBattery] { deviceModel?.connected ?? [] }

    /// Whether the graph draws in its live style: while loading too, so it doesn't look
    /// unavailable during the first second after launch.
    var isGraphAvailable: Bool { loadState != .unavailable }

    /// The legend's charge: empty while loading (the dot and label stay), "—" when unavailable.
    var legendValue: String {
        if let snapshot { return Formatters.percent(snapshot.charge) }
        return loadState == .loading ? "" : "—"
    }

    private var historyTile: some View {
        let chargeLabel = LocalizedStringResource("Charge", bundle: .batteryFeature)
        let charge = ChartSeries(
            id: "charge", color: palette.color(BatteryDropdown.charge), label: chargeLabel,
            values: model.history.elements)
        return Tile(title: nil) {
            HistoryChart(
                series: [charge], range: 0...1, stacked: false,
                label: LocalizedStringResource("Battery charge history", bundle: .batteryFeature),
                isAvailable: isGraphAvailable
            )
            .showsHistoryOnHover(of: BatteryMonitor.id)
            LegendRow(items: [
                LegendItem(color: palette.color(BatteryDropdown.charge), label: chargeLabel, value: legendValue)
            ])
        }
    }
}
