import GaugeCore
import GaugeUI
import SwiftUI

/// The breakdown: a bar of app, wired and compressed memory over the free rest, and a row for each.
struct MemoryBreakdown: View {
    /// The latest usage; `nil` while loading or when unavailable.
    let usage: MemoryUsage?
    let loadState: LoadState
    @Environment(\.dropdownPalette) private var palette

    private static let barHeight: CGFloat = 8

    var body: some View {
        Tile(title: LocalizedStringResource("Breakdown", bundle: .memoryFeature)) {
            bar
            ForEach(MemoryPart.allCases, id: \.self) { part in
                ValueRow(
                    label: part.well.title, value: loadState.text(usage.map { memoryText(part.bytes(of: $0)) }),
                    dot: palette.color(part.well))
            }
            ValueRow(
                label: LocalizedStringResource("Free", bundle: .memoryFeature),
                value: loadState.text(usage.map { memoryText($0.freeBytes) }), dot: .secondary)
        }
    }

    /// The rows below say what the bar shows, so VoiceOver skips it.
    private var bar: some View {
        let shares = usage.map { MemoryPart.shares(of: $0, palette: palette) } ?? []
        return GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(shares.indices, id: \.self) { index in
                    Rectangle()
                        .fill(shares[index].color)
                        .frame(width: geometry.size.width * shares[index].fraction)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: Self.barHeight)
        .background(.quaternary)
        .clipShape(Capsule())
        .dimmedWhenUnavailable(loadState == .unavailable)
        .accessibilityHidden(true)
    }
}
