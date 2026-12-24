import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The first section: the two rates, large, beside the connection, the VPN and the local address. In a
/// Combined summary the module's symbol, as round as the others' rings, beside the two rates.
struct NetworkOverview: View {
    let model: NetworkModel
    let preferences: NetworkPreferences
    let localNetwork: LocalNetworkModel
    let rows: [InterfaceRow]
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    private var usage: NetworkUsage? { model.displayedUsage }
    /// The overview's leading column.
    private static let ratesWidth: CGFloat = 120

    private var loadState: LoadState { LoadState(status: model.status, hasData: usage != nil) }
    /// The adapter in use, or another that is connected.
    private var active: InterfaceRow? {
        let connected = rows.filter(\.isConnected)
        return connected.first { $0.id == model.latest?.primaryInterface } ?? connected.first
    }

    var body: some View {
        if isSummary {
            OverviewSection(rows: [
                speed(
                    "download", usage?.download, symbol: "arrow.down",
                    label: LocalizedStringResource("Download", bundle: .networkFeature)),
                speed(
                    "upload", usage?.upload, symbol: "arrow.up",
                    label: LocalizedStringResource("Upload", bundle: .networkFeature)),
            ]) {
                NetworkCircle(
                    color: palette.color(NetworkDropdown.download), isAvailable: loadState != .unavailable,
                    isConnected: active != nil || model.latest == nil)
            }
        } else {
            overview
        }
    }

    private func speed(
        _ id: String, _ value: Double?, symbol: String, label: LocalizedStringResource
    ) -> OverviewRow {
        OverviewRow(id: id, symbolName: symbol, value: text(value), label: label)
    }

    /// A speed as it is shown: empty while loading, a dash without data.
    private func text(_ value: Double?) -> String {
        loadState.text(value.map { RateFormat.rate($0, options: preferences.rateFormat) })
    }

    private var overview: some View {
        OverviewSection(rows: [connection, vpn, localAddress], leadingAlignment: .leading) {
            VStack(alignment: .leading, spacing: 10) {
                rate(
                    usage?.download, symbol: "arrow.down", well: NetworkDropdown.download,
                    label: LocalizedStringResource("Download", bundle: .networkFeature))
                rate(
                    usage?.upload, symbol: "arrow.up", well: NetworkDropdown.upload,
                    label: LocalizedStringResource("Upload", bundle: .networkFeature))
            }
            // A fixed width, so nothing beside them moves as the digits change. A long speed shrinks.
            .frame(width: Self.ratesWidth, alignment: .leading)
        }
    }

    private func rate(
        _ value: Double?, symbol: String, well: DropdownColorWell, label: LocalizedStringResource
    ) -> some View {
        let color = palette.color(well)
        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.2), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: text(value)).font(.title3).fontWeight(.semibold).monospacedDigit()
                Text(label).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: spoken(value)))
    }

    /// The speed as VoiceOver reads it, with words where none is drawn or only a dash.
    private func spoken(_ value: Double?) -> String {
        if let value { return RateFormat.rate(value, options: preferences.rateFormat) }
        return loadState == .loading
            ? String(localized: "Loading", bundle: .module) : String(localized: "No data", bundle: .module)
    }

    /// The adapter in use, named by its network when that is shown.
    private var connection: OverviewRow {
        let active = active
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
        let value = localNetwork.configuration.map {
            AddressesPresentation.vpnState(isConnected: $0.vpnInterface != nil)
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

/// The module's symbol in a circle, where the other modules have their ring. Dimmed without a connection,
/// which VoiceOver hears in words.
private struct NetworkCircle: View {
    let color: Color
    let isAvailable: Bool
    let isConnected: Bool

    var body: some View {
        let diameter = RingView.diameter(isSummary: true)
        GaugeSymbol(NetworkMonitor.symbolName, gridLineWidth: 2)
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .frame(width: diameter, height: diameter)
            .background(color.opacity(0.2), in: .circle)
            .dimmedWhenUnavailable(!isAvailable || !isConnected)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("Connection", bundle: .module))
            .accessibilityValue(Text("Not connected", bundle: .module))
            // With one, the name and the speeds beside it say all there is.
            .accessibilityHidden(isConnected)
    }
}
