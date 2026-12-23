import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Network dropdown: both rates with the connection beside them, the traffic graph, the
/// adapters, the addresses, this session's totals and the busiest processes.
struct NetworkDetailView: View {
    let model: NetworkModel
    let preferences: NetworkPreferences
    let publicAddresses: PublicAddressModel
    let localNetwork: LocalNetworkModel
    let processes: NetworkProcessModel
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    var customization: DropdownCustomization?

    private var usage: NetworkUsage? { model.displayedUsage }
    private var loadState: LoadState { LoadState(status: model.status, hasData: model.latest != nil) }

    private var rows: [InterfaceRow] {
        NetworkPresentation.rows(
            snapshot: model.latest, usage: usage, showInactive: preferences.showInactiveAdapters,
            showWiFiName: preferences.showWiFiName)
    }

    private var present: Set<String> {
        var ids = Set(NetworkDropdown.sections.map(\.id))
        if !preferences.showPublicAddress { ids.remove(NetworkDropdown.publicAddressID) }
        return ids
    }

    var body: some View {
        SectionedDropdown(customization: customization, sections: NetworkDropdown.sections, present: present) {
            DropdownHeader(
                title: NetworkMonitor.displayName, context: nil,
                values: [
                    .init(
                        symbol: "arrow.down", label: LocalizedStringResource("Download", bundle: .networkFeature),
                        value: headline(usage?.download)),
                    .init(
                        symbol: "arrow.up", label: LocalizedStringResource("Upload", bundle: .networkFeature),
                        value: headline(usage?.upload)),
                ])
        } section: { id in
            section(id)
        }
    }

    @ViewBuilder private func section(_ id: String) -> some View {
        switch id {
        case DropdownSection.overview.id:
            NetworkOverview(
                model: model, preferences: preferences, localNetwork: localNetwork, rows: rows)
        case NetworkDropdown.trafficID:
            NetworkTraffic(
                model: model, preferences: preferences,
                showsRates: !(customization?.visibleSectionIDs.contains(DropdownSection.overview.id) ?? true))
        case NetworkDropdown.interfacesID:
            NetworkInterfaceRows(
                rows: rows, loadState: loadState, options: preferences.rateFormat,
                configuration: localNetwork.configuration)
        case NetworkDropdown.addressesID:
            NetworkAddresses(configuration: localNetwork.configuration, ports: model.latest?.ports ?? [])
        case NetworkDropdown.publicAddressID:
            NetworkPublicAddress(
                section: publicAddresses.section, updatedAt: publicAddresses.updatedAt
            ) { publicAddresses.refresh() }
        case NetworkDropdown.sessionID:
            session
        case NetworkDropdown.processesID:
            NetworkProcesses(
                processes: processes.processes, status: processes.status, options: preferences.rateFormat)
        default:
            EmptyView()
        }
    }

    private var session: some View {
        Tile(title: LocalizedStringResource("This session", bundle: .networkFeature)) {
            PairRow(
                (
                    LocalizedStringResource("Downloaded", bundle: .networkFeature),
                    RateFormat.total(model.sessionReceived)
                ),
                (LocalizedStringResource("Uploaded", bundle: .networkFeature), RateFormat.total(model.sessionSent)))
        }
    }

    private func headline(_ value: Double?) -> String {
        value.map { RateFormat.rate($0, options: preferences.rateFormat) } ?? "—"
    }
}
