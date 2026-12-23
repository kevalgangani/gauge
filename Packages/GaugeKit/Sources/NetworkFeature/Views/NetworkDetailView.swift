import GaugeCore
import GaugeUI
import SwiftUI

/// The Network dropdown: ↓/↑ rates, a mirrored history chart, each adapter's rates and
/// address, the public addresses when that option is on, and the totals for this session
/// (native-ui spec §5.2).
struct NetworkDetailView: View {
    /// The tiles the dropdown can show, top to bottom by default.
    enum TileKind: String, Equatable {
        case traffic, interfaces, addresses, publicAddress, processes, session, apps
    }

    let model: NetworkModel
    let preferences: NetworkPreferences
    let publicAddresses: PublicAddressModel
    let localNetwork: LocalNetworkModel
    let processes: NetworkProcessModel
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    var customization: DropdownCustomization?

    private var usage: NetworkUsage? { model.displayedUsage }

    private var rows: [InterfaceRow] {
        NetworkPresentation.rows(
            snapshot: model.latest, usage: usage, showInactive: preferences.showInactiveAdapters,
            showWiFiName: preferences.showWiFiName)
    }

    private var context: String? {
        guard model.latest != nil else { return nil }
        let ssid = preferences.showWiFiName ? model.latest?.wifi?.ssid : nil
        return NetworkPresentation.headerContext(rows: rows, primary: model.latest?.primaryInterface, ssid: ssid)
    }

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: NetworkMonitor.displayName, context: context,
                values: [
                    .init(symbol: "arrow.down", label: Self.resource("Download"), value: rate(usage?.download)),
                    .init(symbol: "arrow.up", label: Self.resource("Upload"), value: rate(usage?.upload)),
                ])
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        showsPublicAddress: preferences.showPublicAddress,
                        hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? Self.defaultOrder), isSummary: isSummary),
                id: \.self, content: tile)
        }
        .environment(\.dropdownPalette, customization?.palette ?? DropdownPalette())
    }

    @ViewBuilder private func tile(_ kind: TileKind) -> some View {
        switch kind {
        case .traffic:
            NetworkHistoryTile(model: model, options: preferences.rateFormat, layout: preferences.graphLayout)
        case .interfaces:
            NetworkInterfacesTile(
                rows: rows, loadState: LoadState(status: model.status, hasData: model.latest != nil),
                options: preferences.rateFormat, showsBSDNames: preferences.showBSDNames)
        case .addresses:
            NetworkAddressesTile(
                entries: AddressesPresentation.entries(
                    configuration: localNetwork.configuration, ports: model.latest?.ports ?? []))
        case .publicAddress:
            NetworkPublicAddressTile(
                section: publicAddresses.section, updatedAt: publicAddresses.updatedAt
            ) { publicAddresses.refresh() }
        case .processes:
            NetworkProcessesTile(
                processes: processes.processes, status: processes.status, options: preferences.rateFormat)
        case .session:
            NetworkSessionTile(received: model.sessionReceived, sent: model.sessionSent)
        case .apps:
            DropdownAppsTile(bundleIDs: customization?.apps ?? [])
        }
    }

    /// Every section's id in the default order.
    static let defaultOrder = NetworkDropdown.sections.map(\.id)

    /// The tiles to show, in the shown sections' `order`: every tile, except the public
    /// address unless `showsPublicAddress` and the apps row unless `hasApps`.
    static func visibleTiles(
        showsPublicAddress: Bool, hasApps: Bool, order: [String] = defaultOrder
    ) -> [TileKind] {
        order.compactMap(TileKind.init(rawValue:)).filter { kind in
            switch kind {
            case .publicAddress: showsPublicAddress
            case .apps: hasApps
            default: true
            }
        }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .networkFeature)
    }

    private func rate(_ value: Double?) -> String {
        value.map { RateFormat.rate($0, options: preferences.rateFormat) } ?? "—"
    }
}
