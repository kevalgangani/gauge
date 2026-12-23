import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The first section: the two rates, large, beside the connection, the VPN and the local address.
struct NetworkOverview: View {
    let model: NetworkModel
    let preferences: NetworkPreferences
    let localNetwork: LocalNetworkModel
    let rows: [InterfaceRow]
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    private var usage: NetworkUsage? { model.displayedUsage }

    var body: some View {
        OverviewSection(rows: [connection, vpn, localAddress]) {
            VStack(alignment: .leading, spacing: isSummary ? 4 : 10) {
                rate(
                    usage?.download, symbol: "arrow.down", well: NetworkDropdown.download,
                    label: LocalizedStringResource("Download", bundle: .networkFeature))
                rate(
                    usage?.upload, symbol: "arrow.up", well: NetworkDropdown.upload,
                    label: LocalizedStringResource("Upload", bundle: .networkFeature))
            }
            // Beside short rows the rates were squeezed, shrinking one label and not the other.
            // Combined's summary gives them a fixed width, so there they may shrink.
            .fixedSize(horizontal: !isSummary, vertical: true)
        }
    }

    private func rate(
        _ value: Double?, symbol: String, well: DropdownColorWell, label: LocalizedStringResource
    ) -> some View {
        let state = LoadState(status: model.status, hasData: usage != nil)
        let color = palette.color(well)
        let side: CGFloat = isSummary ? 20 : 28
        let shown = state.text(value.map { RateFormat.rate($0, options: preferences.rateFormat) })
        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: side / 2, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: side, height: side)
                .background(color.opacity(0.2), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: shown)
                    .font(isSummary ? .body : .title3)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if !isSummary {
                    Text(label).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: spoken(value, state: state)))
    }

    /// The speed as VoiceOver reads it, with words where none is drawn or only a dash.
    private func spoken(_ value: Double?, state: LoadState) -> String {
        if let value { return RateFormat.rate(value, options: preferences.rateFormat) }
        return state == .loading
            ? String(localized: "Loading", bundle: .module) : String(localized: "No data", bundle: .module)
    }

    /// The adapter in use, named by its network when that is shown.
    private var connection: OverviewRow {
        let connected = rows.filter(\.isConnected)
        let active = connected.first { $0.id == model.latest?.primaryInterface } ?? connected.first
        let ssid = preferences.showWiFiName && active?.kind == .wifi ? model.latest?.wifi?.ssid : nil
        var value = active.map { String(localized: "\($0.displayName) (\($0.id))", bundle: .module) }
        var label = LocalizedStringResource("Connection", bundle: .networkFeature)
        if let active, let ssid, !ssid.isEmpty {
            value = ssid
            label = LocalizedStringResource("\(active.displayName), \(active.id)", bundle: .networkFeature)
        }
        if active == nil, model.latest != nil { value = String(localized: "Not connected", bundle: .module) }
        let state = LoadState(status: model.status, hasData: model.latest != nil)
        let symbol =
            switch active?.kind {
            case .wifi: "wifi"
            case .ethernet: "cable.connector"
            default: "wifi.slash"
            }
        return OverviewRow(id: "connection", symbolName: symbol, value: state.text(value), label: label)
    }

    private var vpn: OverviewRow {
        let value = localNetwork.configuration.map { configuration in
            configuration.vpnInterface == nil
                ? String(localized: "Not connected", bundle: .module)
                : String(localized: "Connected", bundle: .module)
        }
        return OverviewRow(
            id: "vpn", symbolName: localNetwork.vpnInterface == nil ? "lock.open" : "lock", value: value ?? "",
            label: LocalizedStringResource("VPN", bundle: .networkFeature))
    }

    private var localAddress: OverviewRow {
        let configuration = localNetwork.configuration
        return OverviewRow(
            id: "localAddress", symbolName: "network",
            value: configuration.map { AddressesPresentation.localAddress($0) ?? "—" } ?? "",
            label: LocalizedStringResource("Local IP", bundle: .networkFeature))
    }
}
