import AppKit
import GaugeUI
import SwiftUI

/// The Public Address tile: IPv4, IPv6, location (with the country's flag) and provider,
/// each with a spinner in place of its value while its lookup runs, then a footnote naming
/// the service and how long ago it answered, with a Refresh link. An address row copies
/// its address when clicked, and offers "Copy Address" and "Refresh" from a menu shown on
/// hover, a context menu and VoiceOver.
struct NetworkPublicAddressTile: View {
    let section: PublicAddressSection
    /// When an answer last arrived; `nil` before the first.
    let updatedAt: Date?
    /// Looks both families up again.
    let onRefresh: () -> Void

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

    var body: some View {
        Tile(title: LocalizedStringResource("Public Address", bundle: .networkFeature)) {
            addressRow(.ipv4)
            addressRow(.ipv6)
            if section.detailsLoading {
                LoadingValueRow(label: LocalizedStringResource("Location", bundle: .networkFeature))
                LoadingValueRow(label: LocalizedStringResource("Provider", bundle: .networkFeature))
            } else {
                WrappingValueRow(
                    label: LocalizedStringResource("Location", bundle: .networkFeature), value: section.location)
                WrappingValueRow(
                    label: LocalizedStringResource("Provider", bundle: .networkFeature), value: section.provider)
            }
            footnote
        }
    }

    private var footnote: some View {
        TimelineView(.periodic(from: .now, by: Self.footnoteRefresh)) { context in
            HStack(spacing: 0) {
                Text(verbatim: Self.sourceLine(updatedAt: updatedAt, now: context.date) + " · ")
                Button(action: onRefresh) { Text("Refresh", bundle: .module) }
                    .buttonStyle(.link)
                    .accessibilityHint(Text("Looks up the public addresses again", bundle: .module))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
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
