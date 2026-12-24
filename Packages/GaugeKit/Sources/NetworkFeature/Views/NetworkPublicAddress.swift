import GaugeUI
import SwiftUI

/// The public address, opening to IPv4, IPv6, location (with the country's flag) and provider,
/// each with a spinner while its lookup runs, the service that answered and how long ago, and
/// "Copy Address" and "Refresh". Only shown while the option is on.
struct NetworkPublicAddress: View {
    let section: PublicAddressSection
    /// When an answer last arrived; `nil` before the first.
    let updatedAt: Date?
    /// Looks both families up again.
    let onRefresh: () -> Void

    @State private var feedback = CopyFeedback()
    @Environment(\.copyAddress) private var copyAddress

    /// How often the footnote's relative time is brought up to date.
    private static let footnoteRefresh: TimeInterval = 30

    /// The footnote, for example "From geojs.io · 2 min. ago"; just the service before
    /// the first answer.
    nonisolated static func sourceLine(
        updatedAt: Date?, now: Date = Date(), locale: Locale = .autoupdatingCurrent
    ) -> String {
        let from = String(localized: "From \(GeoJSClient.name)", bundle: .module, locale: locale)
        guard let updatedAt else { return from }
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .abbreviated
        formatter.locale = locale
        let age = formatter.localizedString(for: min(updatedAt, now), relativeTo: now)
        return String(localized: "\(from) · \(age)", bundle: .module, locale: locale)
    }

    /// The address worth showing and copying: IPv4, else IPv6.
    private var address: String? { section.ipv4 ?? section.ipv6 }
    private var isLoading: Bool { section.isLoading(.ipv4) || (address == nil && section.isLoading(.ipv6)) }

    var body: some View {
        Tile(title: LocalizedStringResource("Public address", bundle: .networkFeature)) {
            DisclosureRow(id: "network.publicAddress", wraps: true) {
                Text("Public IP", bundle: .module)
            } trailing: {
                if isLoading {
                    LoadingIndicator().frame(height: 8)
                } else if let address {
                    Text(verbatim: PublicAddressSection.wrappable(address))
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel(Text(verbatim: address))
                } else {
                    Text(verbatim: "—").accessibilityLabel(Text("No data", bundle: .module))
                }
            } detail: {
                details
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            addressRow(.ipv4)
            addressRow(.ipv6)
            ValueRow(
                label: LocalizedStringResource("Location", bundle: .networkFeature), value: section.location,
                wraps: true, isLoading: section.detailsLoading)
            ValueRow(
                label: LocalizedStringResource("Provider", bundle: .networkFeature), value: section.provider,
                wraps: true, isLoading: section.detailsLoading)
            TimelineView(.periodic(from: .now, by: Self.footnoteRefresh)) { context in
                Text(verbatim: Self.sourceLine(updatedAt: updatedAt, now: context.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            Button {
                if let address {
                    copyAddress(address)
                    feedback.show()
                }
            } label: {
                (feedback.isShown ? Text("Copied", bundle: .module) : Text("Copy Address", bundle: .module))
                    .frame(maxWidth: .infinity)
            }
            .disabled(!PublicAddressSection.canCopy(address))
            Button(action: onRefresh) {
                Text("Refresh", bundle: .module).frame(maxWidth: .infinity)
            }
            .accessibilityHint(Text("Looks up the public addresses again", bundle: .module))
        }
        .controlSize(.small)
        .padding(.top, 4)
    }

    private func addressRow(_ family: IPFamily) -> some View {
        let label =
            family == .ipv4
            ? LocalizedStringResource("IPv4", bundle: .networkFeature)
            : LocalizedStringResource("IPv6", bundle: .networkFeature)
        let address = section.address(for: family)
        return CopyableAddressRow(
            label: label, address: address,
            spokenLabel: PublicAddressSection.accessibilityLabel(family: family, value: address),
            isLoading: section.isLoading(family), onRefresh: onRefresh)
    }
}
