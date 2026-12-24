import GaugeCore
import GaugeUI
import SwiftUI

/// Disk reads above the centre line and writes below it, with their peaks and, per disk, each
/// drive's rates.
struct DiskActivity: View {
    /// The smallest graph scale, so a near-idle disk doesn't fill the graph with noise.
    static let peakFloor: Double = 1_000_000

    let model: DiskModel
    let mode: DiskActivityMode
    /// Whether the legend says the current rates too: the overview, which does, is hidden.
    let showsRates: Bool
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.samplingInterval) private var samplingInterval

    var body: some View {
        let history = model.rateHistory.elements
        let rates = model.displayedRates
        HistorySection(
            title: LocalizedStringResource("Activity", bundle: .diskFeature),
            graph: .recorded(
                DiskMonitor.activityChart,
                [
                    line("disk.read", history.map(\.readBytesPerSecond), rates?.readBytesPerSecond),
                    line("disk.write", history.map(\.writeBytesPerSecond), rates?.writeBytesPerSecond),
                ]),
            label: LocalizedStringResource("Disk activity", bundle: .diskFeature), isAvailable: rates != nil
        )
        .footer {
            if mode == .perDisk, model.activityStatus != .unavailable, !model.driveRates.isEmpty {
                perDiskRows
            }
        }
    }

    private func line(_ key: String, _ samples: [Double], _ current: Double?) -> LiveLine {
        LiveLine(seriesKey: key, samples: samples, text: legend(samples, current: current))
    }

    /// "peak 412 MB/s" over the ten minutes drawn, after the current rate when it is wanted.
    private func legend(_ samples: [Double], current: Double?) -> String {
        let shown = samples.suffix(GraphRange.liveSampleCount(interval: samplingInterval))
        guard let current, let highest = shown.max() else { return model.activityLoadState.text(nil) }
        let peak = Formatters.bytesPerSecond(highest)
        guard showsRates else { return String(localized: "peak \(peak)", bundle: .module) }
        let rate = Formatters.bytesPerSecond(current)
        return String(localized: "\(rate), peak \(peak)", bundle: .module)
    }

    /// One row per physical drive: its volumes' names, then its read and write rates.
    private var perDiskRows: some View {
        let volumes = model.volumes
        let colors = Self.driveColors(palette)
        return VStack(spacing: 2) {
            ForEach(model.driveRates) { drive in
                let label = DiskSections.label(for: drive, volumes: volumes)
                let read = Formatters.bytesPerSecond(drive.rates.readBytesPerSecond)
                let write = Formatters.bytesPerSecond(drive.rates.writeBytesPerSecond)
                DiskDriveRow(
                    label: label, read: read, write: write, readColor: colors.read, writeColor: colors.write)
            }
        }
    }

    /// The colours of a drive's two dots.
    static func driveColors(_ palette: DropdownPalette) -> (read: Color, write: Color) {
        (palette.color(DiskDropdown.read), palette.color(DiskDropdown.write))
    }

    /// The graph scale: the highest read or write rate in `history`, at least ``peakFloor``.
    static func peak(_ history: [DiskRates]) -> Double {
        history.reduce(peakFloor) { max($0, $1.readBytesPerSecond, $1.writeBytesPerSecond) }
    }
}

/// One drive's name, then its read and write rates, each after a small dot in its legend colour.
struct DiskDriveRow: View {
    let label: String
    let read: String
    let write: String
    let readColor: Color
    let writeColor: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: label).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            rate(read, color: readColor)
            rate(write, color: writeColor)
        }
        .font(.subheadline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text("Read \(read), write \(write)", bundle: .module))
    }

    private func rate(_ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            SeriesDot(color: color)
            // As wide as the widest rate, so the dot and the name's end stay put as the digits change.
            ZStack(alignment: .trailing) {
                ForEach(DiskMonitor.reservedRateTexts, id: \.self) { Text(verbatim: $0).hidden() }
                Text(verbatim: text).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
        }
    }
}
