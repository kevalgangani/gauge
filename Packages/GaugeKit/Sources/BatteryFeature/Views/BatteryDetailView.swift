import GaugeCore
import GaugeUI
import SwiftUI

/// The Battery dropdown: the overview, charge history, health, power, the apps using the most
/// energy, the line that leads to Bluetooth and the apps row, in the order the user chose.
struct BatteryDetailView: View {
    let model: BatteryModel
    /// The apps using the most energy; nil in previews without them.
    let energy: EnergyModel?
    /// The user's temperature unit, read on every render so a change shows at once.
    let temperatureUnit: @MainActor () -> TemperatureUnit
    /// The charge below which the overview is red; nil while the warning is off.
    let lowChargeLimit: @MainActor () -> Double?
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    let customization: DropdownCustomization?

    init(
        model: BatteryModel, energy: EnergyModel? = nil,
        temperatureUnit: @escaping @MainActor () -> TemperatureUnit,
        lowChargeLimit: @escaping @MainActor () -> Double?, customization: DropdownCustomization? = nil
    ) {
        self.model = model
        self.energy = energy
        self.temperatureUnit = temperatureUnit
        self.lowChargeLimit = lowChargeLimit
        self.customization = customization
    }

    private var snapshot: BatterySnapshot? { model.displayedSnapshot }
    /// Loading until the first read; unavailable only on a failed read.
    private var loadState: LoadState { LoadState(status: model.status, hasData: snapshot != nil) }

    /// Whether the Energy use section lists any rows; its row count set to None hides it.
    var showsEnergy: Bool { (energy?.limit ?? 0) > 0 }

    var body: some View {
        SectionedDropdown(customization: customization, sections: BatteryDropdown.sections, present: present) {
            DropdownHeader(
                title: BatteryMonitor.displayName, context: nil,
                value: snapshot.map { Formatters.percent($0.charge) }, unit: nil, isLoading: loadState == .loading)
        } section: { id in
            section(id)
        }
    }

    /// A Mac with a battery has all of these; the energy list only when it has rows to hold.
    private var present: Set<String> {
        let always = [
            DropdownSection.overview.id, BatteryDropdown.historyID, BatteryDropdown.healthID,
            BatteryDropdown.powerID, BatteryDropdown.devicesID,
        ]
        return Set(always + (showsEnergy ? [BatteryDropdown.energyID] : []))
    }

    @ViewBuilder private func section(_ id: String) -> some View {
        switch id {
        case DropdownSection.overview.id:
            BatteryOverview(snapshot: snapshot, loadState: loadState, lowChargeLimit: lowChargeLimit())
        case BatteryDropdown.historyID: history
        case BatteryDropdown.healthID:
            BatteryHealth(
                snapshot: snapshot, maximumCapacity: model.displayedMaximumCapacity, loadState: loadState,
                temperatureUnit: temperatureUnit())
        case BatteryDropdown.powerID:
            BatteryPower(
                snapshot: snapshot, systemWatts: model.displayedSystemWatts, loadState: loadState,
                // Temperature was in Power before Health got it: hiding Health must not take it away.
                temperatureUnit: customization?.isShown(BatteryDropdown.healthID) == false ? temperatureUnit() : nil)
        case BatteryDropdown.energyID: energyUse
        case BatteryDropdown.devicesID: RelatedModuleRow("bluetooth")
        default: EmptyView()
        }
    }

    private var history: some View {
        // Empty while loading, so the dot and the label stay.
        let text = snapshot.map { Formatters.percent($0.charge) } ?? (loadState == .loading ? "" : "—")
        return HistorySection(
            title: LocalizedStringResource("Charge history", bundle: .batteryFeature),
            graph: .recorded(
                BatteryDropdown.chargeChart,
                [LiveLine(seriesKey: BatteryDropdown.chargeSeriesKey, samples: model.history.elements, text: text)]),
            label: LocalizedStringResource("Battery charge history", bundle: .batteryFeature),
            isAvailable: loadState != .unavailable,
            // Ten minutes of a charge say little.
            opensAt: .day)
    }

    private var powerColumn: ProcessColumn<Double> {
        ProcessColumn(title: LocalizedStringResource("Power", bundle: .batteryFeature)) {
            BatteryText.energyUse(watts: $0)
        }
    }

    private var energyUse: some View {
        ProcessSection(
            title: LocalizedStringResource("Energy use", bundle: .batteryFeature), rows: energy?.rows ?? [],
            columns: [powerColumn],
            loadState: energy?.loadState ?? .loading,
            emptyText: LocalizedStringResource("No processes to show", bundle: .batteryFeature),
            // The rows must not look like a breakdown of the Power section's Whole Mac.
            note: LocalizedStringResource(
                """
                Processor energy of your own processes. The display, graphics and system processes aren't \
                counted, so this doesn't add up to what the whole Mac uses.
                """, bundle: .batteryFeature))
    }
}
