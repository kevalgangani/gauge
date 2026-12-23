import SwiftUI

/// One part of a ``RingView``: its length is the size of the part, its fill how much of it is in use.
///
/// Memory's parts are full, `RingPart(fraction: 0.44, color: blue)`. Four of fourteen cores at 42%
/// are `RingPart(fraction: 4 / 14, color: teal, fill: 0.42)`.
public struct RingPart: Sendable, Equatable {
    /// The share of the whole ring, 0...1.
    public let fraction: Double
    /// The part's colour; use a ``GaugeColor`` member or the dropdown's palette.
    public let color: Color
    /// How much of the part is in use, 0...1.
    public let fill: Double

    /// Creates a part. Values outside 0...1 are drawn as the nearest one inside.
    public init(fraction: Double, color: Color, fill: Double = 1) {
        self.fraction = fraction
        self.color = color
        self.fill = fill
    }
}

/// The ring at the start of a dropdown, after the one in Apple's Sleep Score: thick segments
/// clockwise from the top, with the value in the middle.
///
/// A part that isn't all in use is dimmed, and filled from the inside by how much is. What the parts
/// leave is a segment too: a pale version of a single part, or the track colour beside several.
///
/// It is drawn by hand because macOS has no control for it, and Swift Charts keeps too much memory
/// in use. The colours are system colours, so they follow light, dark and Increase Contrast. In a
/// Combined summary (`\.isDropdownSummary`) the ring is smaller.
public struct RingView: View {
    private static let diameter: CGFloat = 92
    private static let summaryDiameter: CGFloat = 50
    /// How strongly the unused share of a part is drawn, and the rest beside a single part.
    private static let unusedOpacity = 0.28
    private static let restOpacity = 0.26

    private let parts: [RingPart]
    private let valueText: String?
    private let label: LocalizedStringResource
    private let isAvailable: Bool
    @Environment(\.isDropdownSummary) private var isSummary

    /// Creates a ring.
    ///
    /// - Parameters:
    ///   - parts: The parts, clockwise from the top. One larger than what the parts before it leave
    ///     is cut to that.
    ///   - valueText: The formatted value in the middle, for example "24%"; `nil` shows "—".
    ///   - label: What VoiceOver calls the ring, for example "CPU load". It reads the value in the
    ///     middle; the dropdown lists the parts.
    ///   - isAvailable: `false` dims the ring, shows "—" and reads "No data".
    public init(parts: [RingPart], valueText: String?, label: LocalizedStringResource, isAvailable: Bool = true) {
        self.parts = parts
        self.valueText = valueText
        self.label = label
        self.isAvailable = isAvailable
    }

    private var shownText: String? { isAvailable ? valueText : nil }

    /// The ring.
    public var body: some View {
        let diameter = isSummary ? Self.summaryDiameter : Self.diameter
        ZStack {
            ring
                // Only the ring dims: a "—" must stay readable.
                .dimmedWhenUnavailable(!isAvailable)
            Text(verbatim: ValueRow.displayText(shownText))
                .font(.system(size: diameter * 0.2, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: diameter * RingSegmentShape.innerRatio * 0.9)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: ValueRow.spokenText(shownText)))
    }

    private var ring: some View {
        let segments = RingLayout.segments(parts)
        return ZStack {
            ForEach(segments.indices, id: \.self) { index in
                segment(segments[index])
            }
        }
    }

    @ViewBuilder private func segment(_ segment: RingLayout.Segment) -> some View {
        let whole = RingSegmentShape(start: segment.start, end: segment.end)
        if let color = segment.color {
            if segment.isRest {
                whole.fill(color.opacity(Self.restOpacity))
            } else if segment.fill < 1 {
                whole.fill(color.opacity(Self.unusedOpacity))
                RingSegmentShape(start: segment.start, end: segment.end, fill: segment.fill).fill(color)
            } else {
                whole.fill(color)
            }
        } else {
            whole.fill(.quaternary)
        }
    }
}
