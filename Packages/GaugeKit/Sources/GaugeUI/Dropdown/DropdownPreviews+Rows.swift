import SwiftUI

/// One of each shared row, for Xcode previews and the render tests.
@MainActor
enum RowPreviewData {
    private static let sections = ["temperatures", "fans", "disks", "network", "gpu", "notes"].map {
        DropdownSection(id: $0, title: .verbatim("Section"))
    }

    /// A dropdown made of the shared rows. Give it a ``DisclosureSelection`` with "cpu" to open a row.
    static var dropdown: some View {
        SectionedDropdown(customization: nil, sections: sections) {
            DropdownHeader(title: .verbatim("Rows"))
        } section: { id in
            section(id)
        }
        .environment(\.dropdownVisibleHeight, 1200)
        .environment(\.openModuleSettings) {}
        .environment(
            \.relatedModules,
            RelatedModulesAction(
                summary: { _ in RelatedSummary(title: .verbatim("GPU"), symbolName: "gauge.gpu", value: "17%") },
                open: { _ in })
        )
    }

    @ViewBuilder private static func section(_ id: String) -> some View {
        switch id {
        case "temperatures":
            Tile(title: .verbatim("Temperatures")) {
                group("cpu", name: "CPU, average of 14", value: "58 °C")
                group("gpu", name: "GPU, average of 8", value: "52 °C")
                ValueRow(label: "Wi-Fi", value: "46 °C")
                ValueRow(label: "Battery", value: nil)
            }
        case "fans":
            Tile(title: .verbatim("Fans"), qualifier: "1,350 to 5,777 rpm") {
                BarRow(inline: "Fan 1", value: "1,860 rpm", fraction: 0.12, color: GaugeColor.capacity)
                BarRow(inline: "Fan 2", value: "994 rpm", fraction: nil, color: GaugeColor.capacity)
            }
        case "disks":
            Tile(title: .verbatim("Disks")) {
                BarRow(
                    name: "Macintosh HD", value: "382.3 GB free", fraction: 0.62, color: GaugeColor.capacity,
                    leading: "Internal", trailing: "612.4 of 994.7 GB used", symbolName: "internaldrive")
                BarRow(
                    name: "Backup of a long name that is cut", value: "140 GB free", fraction: 0.93, color: .red,
                    leading: "External", trailing: "1.86 of 2 TB used", symbolName: "externaldrive"
                ) {
                    Button {
                    } label: {
                        Image(systemName: "eject").frame(width: 22, height: 18)
                    }
                    .buttonStyle(.borderless)
                }
            }
        case "network":
            Tile(title: .verbatim("This session")) {
                PairRow((.verbatim("Downloaded"), "118.24 GB"), (.verbatim("Uploaded"), "2.4 GB"))
                ValueRow(label: "Download", value: "8.4 MB/s", dot: GaugeColor.download)
                ValueRow(label: "IPv6 address", value: "2405:201:201c:5258:6:40ad:b56e:9ade", wraps: true)
                ValueRow(label: "Public IP", value: nil, isLoading: true)
            }
        case "gpu": RelatedModuleRow("gpu")
        default:
            Tile(title: .verbatim("Notes")) {
                WarningLabel(Text(verbatim: "Couldn't confirm that the MacBook Pro Microphone is muted."))
                LoadStateView(.loading) { EmptyView() }
                LoadStateView(.unavailable) { EmptyView() }
            }
        }
    }

    private static func group(_ id: String, name: String, value: String) -> some View {
        DisclosureRow(id: id, trailing: value) {
            Text(verbatim: name)
        } detail: {
            VStack(spacing: 2) {
                PairRow((.verbatim("CPU die 1"), "62 °C"), (.verbatim("CPU die 3"), "60 °C"))
                PairRow((.verbatim("CPU die 2"), "61 °C"))
            }
        }
    }
}

#Preview("Rows, light") { RowPreviewData.dropdown.preferredColorScheme(.light) }

#Preview("Rows, dark") { RowPreviewData.dropdown.preferredColorScheme(.dark) }
