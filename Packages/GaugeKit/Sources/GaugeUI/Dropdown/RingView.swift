import SwiftUI

/// One coloured share of a ``RingView``, such as CPU time spent in the kernel.
public struct RingPart: Sendable, Equatable {
    /// The share of the whole ring, 0...1.
    public let fraction: Double
    /// The part's colour; use a ``GaugeColor`` member or the dropdown's palette.
    public let color: Color

    /// Creates a part.
    public init(fraction: Double, color: Color) {
        self.fraction = fraction
        self.color = color
    }
}

/// The ring at the start of a dropdown: coloured parts clockwise from the top over a faint track,
/// with the value in the middle.
///
/// It is drawn by hand because macOS has no control for it. The parts use system colours and the
/// track a system fill, so both follow light, dark and Increase Contrast. In a Combined summary
/// (`\.isDropdownSummary`) the ring is smaller.
public struct RingView: View {
    /// A part's place on the ring, as fractions of a turn from the top.
    struct Arc: Equatable {
        var start: Double
        var end: Double
        let color: Color
    }

    /// The measurements of a ring, in points.
    private struct Size {
        let diameter: CGFloat
        let lineWidth: CGFloat
        let valueSize: CGFloat

        static let full = Size(diameter: 92, lineWidth: 9, valueSize: 20)
        static let summary = Size(diameter: 50, lineWidth: 5, valueSize: 12)

        /// The gap between two parts as a fraction of a turn.
        var gap: Double { Double(2 / (.pi * (diameter - lineWidth))) }
    }

    private let parts: [RingPart]
    private let valueText: String?
    private let label: LocalizedStringResource
    private let isAvailable: Bool
    @Environment(\.isDropdownSummary) private var isSummary

    /// Creates a ring.
    ///
    /// - Parameters:
    ///   - parts: The parts, clockwise from the top. Each is clamped to 0...1 and to what the
    ///     parts before it leave.
    ///   - valueText: The formatted value in the middle, for example "24%"; `nil` shows "—".
    ///   - label: What VoiceOver calls the ring, for example "CPU load".
    ///   - isAvailable: `false` dims the ring, shows "—" and reads "No data".
    public init(parts: [RingPart], valueText: String?, label: LocalizedStringResource, isAvailable: Bool = true) {
        self.parts = parts
        self.valueText = valueText
        self.label = label
        self.isAvailable = isAvailable
    }

    /// Where each part is drawn. A part another one follows ends `gap` of a turn early, but keeps
    /// at least half its length, so a tiny part doesn't vanish. Parts with no share are left out.
    static func arcs(_ parts: [RingPart], gap: Double) -> [Arc] {
        var total = 0.0
        var arcs: [Arc] = []
        for part in parts {
            let start = total
            total = min(start + CapacityBar.fillFraction(part.fraction), 1)
            if total > start { arcs.append(Arc(start: start, end: total, color: part.color)) }
        }
        guard arcs.count > 1 else { return arcs }
        // On a full ring the first part follows the last.
        let followed = total < 1 ? arcs.count - 1 : arcs.count
        for index in 0..<followed {
            let length = arcs[index].end - arcs[index].start
            arcs[index].end = arcs[index].start + max(length - gap, length / 2)
        }
        return arcs
    }

    /// What VoiceOver reads as the value.
    static func spokenValue(_ valueText: String?, isAvailable: Bool) -> String {
        ValueRow.spokenText(isAvailable ? valueText : nil)
    }

    /// The ring.
    public var body: some View {
        let size = isSummary ? Size.summary : .full
        ZStack {
            ring(size)
                // Only the ring dims: a "—" must stay readable.
                .dimmedWhenUnavailable(!isAvailable)
            Text(verbatim: ValueRow.displayText(isAvailable ? valueText : nil))
                .font(.system(size: size.valueSize, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(size.lineWidth)
        }
        .frame(width: size.diameter, height: size.diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: Self.spokenValue(valueText, isAvailable: isAvailable)))
    }

    private func ring(_ size: Size) -> some View {
        let arcs = Self.arcs(parts, gap: size.gap)
        return ZStack {
            Circle().stroke(.quaternary, lineWidth: size.lineWidth)
            ForEach(arcs.indices, id: \.self) { index in
                Circle()
                    .trim(from: arcs[index].start, to: arcs[index].end)
                    .stroke(arcs[index].color, lineWidth: size.lineWidth)
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(size.lineWidth / 2)
    }
}
