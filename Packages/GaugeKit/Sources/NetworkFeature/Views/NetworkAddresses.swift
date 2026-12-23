import GaugeUI
import SwiftUI
import SystemKit

/// The local address, opening to the primary interface, every address, the routers, the DNS
/// servers and the VPN. Address rows copy when clicked. Read locally; nothing is sent.
struct NetworkAddresses: View {
    let configuration: NetworkConfiguration?
    let ports: [HardwarePort]

    var body: some View {
        Tile(title: LocalizedStringResource("Addresses", bundle: .networkFeature)) {
            if let configuration {
                DisclosureRow(
                    id: "network.localAddress",
                    trailing: AddressesPresentation.localAddress(configuration) ?? "—"
                ) {
                    Text("Local IP", bundle: .module)
                } detail: {
                    details(AddressesPresentation.entries(configuration: configuration, ports: ports))
                }
            } else {
                LoadingIndicator().frame(maxWidth: .infinity)
            }
        }
    }

    private func details(_ entries: [AddressEntry]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(entries) { entry in
                if entry.isCopyable {
                    CopyableAddressRow(label: entry.label, address: entry.value, spokenLabel: entry.spokenLabel)
                } else {
                    ValueRow(label: entry.label, value: entry.value, wraps: true)
                }
            }
        }
    }
}
