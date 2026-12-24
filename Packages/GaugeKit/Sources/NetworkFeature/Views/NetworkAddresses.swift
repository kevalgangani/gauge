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
                let address = AddressesPresentation.localAddress(configuration)
                DisclosureRow(id: "network.localAddress", wraps: true) {
                    Text("Local IP", bundle: .module)
                } trailing: {
                    // An IPv6 address may break after a colon; VoiceOver reads it whole.
                    Text(verbatim: PublicAddressSection.wrappable(address ?? "—"))
                        .accessibilityLabel(address.map { Text(verbatim: $0) } ?? Text("No data", bundle: .module))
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
