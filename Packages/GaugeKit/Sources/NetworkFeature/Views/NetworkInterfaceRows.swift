import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// A row for each Wi-Fi and Ethernet adapter, opening to its address and Wi-Fi link, then one
/// for the VPN, opening to the tunnel's addresses.
struct NetworkInterfaceRows: View {
    let rows: [InterfaceRow]
    let loadState: LoadState
    let options: RateFormatOptions
    /// The routing state the VPN row is read from; nil until it is known.
    let configuration: NetworkConfiguration?

    var body: some View {
        Tile(title: LocalizedStringResource("Interfaces", bundle: .networkFeature)) {
            // Adapters read before repeated failures stay listed, their speeds as "—".
            if rows.isEmpty {
                LoadStateView(loadState) {
                    Text("No network adapters", bundle: .module).foregroundStyle(.secondary)
                }
            } else {
                ForEach(rows) { adapter($0) }
            }
            if let configuration { vpn(configuration) }
        }
    }

    /// `text` with a space between a digit and a letter made one that doesn't break, so a number
    /// never ends a line without its unit.
    static func keepingUnits(_ text: String) -> String {
        text.replacing(#/(\d) (?=\p{L})/#) { "\($0.1)\u{00A0}" }
    }

    private func name(_ name: Text, bsdName: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            name
            if let bsdName {
                Text("(\(bsdName))", bundle: .module).foregroundStyle(.secondary)
            }
        }
    }

    private func adapter(_ row: InterfaceRow) -> some View {
        var address: String?
        if case .connected(_, let found) = row.state { address = found }
        let wifiDetail = row.isConnected ? row.wifiDetail : nil
        return DisclosureRow(
            id: "network.interface.\(row.id)", canOpen: address != nil || wifiDetail != nil,
            wraps: true, trailing: Self.keepingUnits(state(of: row))
        ) {
            name(Text(verbatim: row.displayName), bsdName: row.displayName == row.id ? nil : row.id)
        } detail: {
            VStack(alignment: .leading, spacing: 4) {
                if let address {
                    CopyableAddressRow(
                        label: LocalizedStringResource("Address", bundle: .networkFeature), address: address,
                        spokenLabel: String(localized: "\(row.displayName) address, \(address)", bundle: .module))
                }
                if let wifiDetail {
                    Text(verbatim: Self.keepingUnits(wifiDetail)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func state(of row: InterfaceRow) -> String {
        switch row.state {
        case .connected(let rate, _):
            let download = rate.map { RateFormat.rate($0.download, options: options) } ?? "—"
            let upload = rate.map { RateFormat.rate($0.upload, options: options) } ?? "—"
            return String(localized: "\(download) down, \(upload) up", bundle: .module)
        case .notConnected: return String(localized: "Not connected", bundle: .module)
        case .off: return String(localized: "Off", bundle: .module)
        }
    }

    private func vpn(_ configuration: NetworkConfiguration) -> some View {
        let tunnel = configuration.vpnInterface
        let addresses = tunnel.map { AddressesPresentation.addresses(of: $0, in: configuration) } ?? []
        let state = AddressesPresentation.vpnState(isConnected: tunnel != nil)
        return DisclosureRow(id: "network.vpn", canOpen: !addresses.isEmpty, wraps: true, trailing: state) {
            name(Text("VPN", bundle: .module), bsdName: tunnel)
        } detail: {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(addresses) { entry in
                    CopyableAddressRow(label: entry.label, address: entry.value, spokenLabel: entry.spokenLabel)
                }
            }
        }
    }
}
