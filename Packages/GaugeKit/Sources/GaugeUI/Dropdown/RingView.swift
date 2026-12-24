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
    /// How much of the hole's width the text may take, so it stays clear of the ring.
    private static let textShare = 0.75
    /// The unit's size as a share of the diameter; larger in the small ring, to stay readable.
    private static let unitShare = 0.11
    private static let summaryUnitShare = 0.15
    /// How strongly the unused share of a part is drawn, and the rest beside a single part.
    private static let unusedOpacity = 0.28
    private static let restOpacity = 0.26

    private let parts: [RingPart]
    private let valueText: String?
    private let unitText: String?
    private let label: LocalizedStringResource
    private let isAvailable: Bool
    private let spokenValue: String?
    @Environment(\.isDropdownSummary) private var isSummary

    /// Creates a ring.
    ///
    /// - Parameters:
    ///   - parts: The parts, clockwise from the top. One larger than what the parts before it leave
    ///     is cut to that.
    ///   - valueText: The formatted value in the middle, for example "24%"; `nil` shows "—".
    ///   - unitText: The value's unit on a small line under it, for example "min"; `nil` for none.
    ///   - label: What VoiceOver calls the ring, for example "CPU load". It reads the value in the
    ///     middle; the dropdown lists the parts.
    ///   - isAvailable: `false` dims the ring, shows "—" and reads "No data".
    ///   - spokenValue: What VoiceOver reads instead of the value and unit, where the middle is too small
    ///     to say it whole, such as "66°C" for "66°".
    public init(
        parts: [RingPart], valueText: String?, unitText: String? = nil, label: LocalizedStringResource,
        isAvailable: Bool = true, spokenValue: String? = nil
    ) {
        self.parts = parts
        self.valueText = valueText
        self.unitText = unitText
        self.label = label
        self.isAvailable = isAvailable
        self.spokenValue = spokenValue
    }

    /// The ring's width and height, for something drawn in its place at the same size.
    public static func diameter(isSummary: Bool) -> CGFloat { isSummary ? summaryDiameter : diameter }

    private var shownText: String? { isAvailable ? valueText : nil }

    private var shownUnit: String? { shownText == nil ? nil : unitText }

    /// The ring.
    public var body: some View {
        let diameter = Self.diameter(isSummary: isSummary)
        ZStack {
            ring
                // Only the ring dims: a "—" must stay readable.
                .dimmedWhenUnavailable(!isAvailable)
            middle(diameter)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: spokenText))
    }

    private var spokenText: String {
        if let spokenValue, shownText?.isEmpty == false { return spokenValue }
        return [ValueRow.spokenText(shownText), shownUnit].compactMap(\.self).joined(separator: " ")
    }

    /// The value, over its unit when it has one.
    private func middle(_ diameter: CGFloat) -> some View {
        let unitShare = isSummary ? Self.summaryUnitShare : Self.unitShare
        return VStack(spacing: -diameter * 0.015) {
            Text(verbatim: ValueRow.displayText(shownText))
                .font(.system(size: diameter * (shownUnit == nil ? 0.2 : 0.21), weight: .bold, design: .rounded))
                .monospacedDigit()
            if let shownUnit {
                Text(verbatim: shownUnit)
                    .font(.system(size: diameter * unitShare, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: diameter * RingSegmentShape.innerRatio * Self.textShare)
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
