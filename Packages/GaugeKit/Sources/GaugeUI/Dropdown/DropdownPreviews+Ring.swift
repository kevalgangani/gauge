import SwiftUI

/// Sample rings for Xcode previews and the render tests: the ones on the design's `RingBoth` picture.
@MainActor
enum RingPreviewData {
    /// Four efficiency cores at 42% and ten performance cores at 17%.
    static let cores = [
        RingPart(fraction: 4.0 / 14, color: .teal, fill: 0.42),
        RingPart(fraction: 10.0 / 14, color: GaugeColor.capacity, fill: 0.17),
    ]
    /// App, wired and compressed memory.
    static let memory = [
        RingPart(fraction: 0.44, color: GaugeColor.memoryApp), RingPart(fraction: 0.11, color: GaugeColor.memoryWired),
        RingPart(fraction: 0.24, color: GaugeColor.memoryCompressed),
    ]
    private static let disk = [RingPart(fraction: 0.62, color: GaugeColor.capacity)]

    /// The rings at both sizes, the large ones with the rows that name their parts.
    static var rings: some View {
        VStack(alignment: .leading, spacing: 0) {
            example(cores, "24%") {
                ValueRow(label: "4 efficiency cores", value: "42%", dot: .teal)
                ValueRow(label: "10 performance cores", value: "17%", dot: GaugeColor.capacity)
            }
            Divider()
            example(memory, "79%") {
                ValueRow(label: "App", value: "44%", dot: GaugeColor.memoryApp)
                ValueRow(label: "Wired", value: "11%", dot: GaugeColor.memoryWired)
                ValueRow(label: "Compressed", value: "24%", dot: GaugeColor.memoryCompressed)
                ValueRow(label: "Free", value: "21%", dot: .gray.opacity(0.3))
            }
            Divider()
            example(disk, "62%") {
                ValueRow(label: "Used", value: "62%", dot: GaugeColor.capacity)
                ValueRow(label: "Free", value: "38%", dot: GaugeColor.capacity.opacity(0.26))
            }
            Divider()
            HStack(spacing: 13) {
                ring(cores, "24%")
                ring([RingPart(fraction: 0.17, color: GaugeColor.gpu)], "17%")
                ring(memory, "79%")
                ring([RingPart(fraction: 0.62, color: GaugeColor.temperature)], "62°")
                ring([RingPart(fraction: 1, color: GaugeColor.battery)], "100%")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .environment(\.isDropdownSummary, true)
        }
    }

    private static func example(
        _ parts: [RingPart], _ value: String, @ViewBuilder rows: () -> some View
    ) -> some View {
        HStack(spacing: 18) {
            ring(parts, value)
            VStack(spacing: 8, content: rows)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    private static func ring(_ parts: [RingPart], _ value: String) -> RingView {
        RingView(parts: parts, valueText: value, label: .verbatim("Sample"))
    }
}

#Preview("Rings, light") { RingPreviewData.rings.frame(width: 340).preferredColorScheme(.light) }

#Preview("Rings, dark") { RingPreviewData.rings.frame(width: 340).preferredColorScheme(.dark) }
