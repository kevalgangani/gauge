import SwiftUI
import SystemKit

/// Sample process lists, one row open, for Xcode previews and the render tests.
@MainActor
enum ProcessPreviewData {
    private struct Rates: Sendable {
        let download: Double
        let upload: Double
    }

    private static func subject(_ name: String, _ path: String, pid: Int32) -> ProcessSubject {
        let process = ProcessIdentity(pid: pid, startedAt: 1)
        return ProcessSubject(
            id: .app(path: path), name: name, appPath: path, filePath: path, showTargets: [process],
            quitTargets: [process])
    }

    private static let apps = [
        subject("Safari", "/Applications/Safari.app", pid: 1),
        subject("Photos", "/System/Applications/Photos.app", pid: 2),
        subject("Music", "/System/Applications/Music.app", pid: 3),
        subject("Mail", "/System/Applications/Mail.app", pid: 4),
    ]

    private static func dropdown(@ViewBuilder _ section: () -> some View) -> some View {
        DropdownContainer(maxHeight: 900) {
            DropdownHeader(title: .verbatim("Processes"))
        } content: {
            section()
        }
        .environment(\.disclosureSelection, DisclosureSelection(openID: apps[0].disclosureID))
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Shares of one core, as CPU lists them.
    static var cpu: some View {
        let values = [1.42, 0.386, 0.213, 0.064]
        let breakdown = ProcessBreakdown(
            members: [
                .init(id: 11, name: "Safari Graphics and Media", value: 0.613),
                .init(id: 12, name: "Safari Networking", value: 0.521), .init(id: 1, name: "Safari", value: 0.203),
            ],
            otherCount: 6, otherValue: 0.083)
        return dropdown {
            ProcessSection(
                title: .verbatim("Top processes"),
                rows: zip(apps, values).map {
                    ProcessListRow(subject: $0, value: $1, breakdown: $0 == apps[0] ? breakdown : ProcessBreakdown())
                },
                columns: [
                    ProcessColumn(title: .verbatim("CPU")) { $0.formatted(.percent.precision(.fractionLength(1))) }
                ],
                loadState: .ready, emptyText: .verbatim("No processes to show"),
                note: .verbatim("Processes of other users and the system aren't shown."))
        }
    }

    /// Two rates a row, as Network lists them.
    static var network: some View {
        let rates = [(7_600, 310), (620, 840), (148, 2), (31, 12)].map {
            Rates(download: Double($0.0) * 1_000, upload: Double($0.1) * 1_000)
        }
        let breakdown = ProcessBreakdown(members: [
            .init(id: 12, name: "Safari Networking", value: Rates(download: 6_500_000, upload: 267_000)),
            .init(id: 1, name: "Safari", value: Rates(download: 1_100_000, upload: 43_000)),
        ])
        return dropdown {
            ProcessSection(
                title: .verbatim("Top processes"),
                rows: zip(apps, rates).map {
                    ProcessListRow(subject: $0, value: $1, breakdown: $0 == apps[0] ? breakdown : ProcessBreakdown())
                },
                columns: [
                    ProcessColumn(title: .verbatim("Down")) { text($0.download) },
                    ProcessColumn(title: .verbatim("Up")) { text($0.upload) },
                ],
                loadState: .ready, emptyText: .verbatim("No network activity"))
        }
    }

    private nonisolated static func text(_ rate: Double) -> String {
        rate >= 1_000_000
            ? "\((rate / 1_000_000).formatted(.number.precision(.fractionLength(1)))) MB/s"
            : "\((rate / 1_000).formatted(.number.precision(.fractionLength(0)))) kB/s"
    }
}

#Preview("Processes, light") { ProcessPreviewData.cpu.preferredColorScheme(.light) }

#Preview("Processes, two columns, dark") { ProcessPreviewData.network.preferredColorScheme(.dark) }
