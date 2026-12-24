import SwiftUI

extension EnvironmentValues {
    /// Whether rows are drawn quieter, with grey labels and regular values: under the line of an open
    /// ``DisclosureRow`` and in a Combined summary.
    @Entry var isQuietRow = false
    /// Whether rows are drawn on a background in the accent colour: all in white, their quieter parts too.
    @Entry var isOnAccent = false
}

extension View {
    /// Draws a row in white while it is highlighted in the accent colour, as macOS's menus do.
    public func whiteOnAccent(_ isHighlighted: Bool) -> some View {
        foregroundStyle(isHighlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .environment(\.isOnAccent, isHighlighted)
    }
}

/// The value at the right edge of a row, the same in every row that has one.
///
/// It shows "—" for `nil` and nothing while loading (an empty text, from
/// ``GaugeCore/LoadState/text(_:)``). VoiceOver reads those as "No data" and "Loading".
public struct RowValue: View {
    let text: String?
    var lines = 1
    /// Whether it says that something isn't there or is off, such as "Not connected".
    var isAway = false

    /// The value.
    public var body: some View { SpokenValue(text).rowValueStyle(lines: lines, isAway: isAway) }
}

/// A value as text, with words for VoiceOver where there is none.
public struct SpokenValue: View {
    private let text: String?
    private let spoken: String?

    /// Creates the text. It shows "—" for `nil` and nothing for an empty one, as while loading.
    ///
    /// - Parameters:
    ///   - text: The value.
    ///   - spoken: The value as VoiceOver should read it, when `text` has marks in it that are only for
    ///     the eye, such as the places where a long address may break.
    public init(_ text: String?, spoken: String? = nil) {
        self.text = text
        self.spoken = spoken
    }

    /// The text.
    public var body: some View {
        Text(verbatim: ValueRow.displayText(text))
            .accessibilityLabel(Text(verbatim: ValueRow.spokenText(spoken ?? text)))
    }
}

extension View {
    /// Draws a value that isn't a plain ``RowValue``, such as several columns, like one.
    func rowValueStyle(lines: Int = 1, isAway: Bool = false) -> some View {
        modifier(RowValueStyle(lines: lines, isAway: isAway))
    }
}

private struct RowValueStyle: ViewModifier {
    let lines: Int
    let isAway: Bool
    @Environment(\.isQuietRow) private var isQuiet

    func body(content: Content) -> some View {
        content
            .fontWeight(isQuiet || isAway ? .regular : .semibold)
            .foregroundStyle(isAway ? .secondary : .primary)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Places a label at the left edge and a value at the right one, on the same baseline: the line
/// every row is made of. A label too long for its place is cut short, not the value.
struct RowLineLayout: Layout {
    /// Whether the value may take more lines. It does so only when it doesn't fit beside the label
    /// at ``labelShare`` of the width.
    var wraps = false

    /// The least space between label and value.
    private static let gap: CGFloat = 6
    /// The most of the width a label keeps beside a value that wraps.
    private static let labelShare: CGFloat = 0.45

    private struct Places {
        let label: ProposedViewSize
        let value: ProposedViewSize
        let ideal: CGFloat
    }

    private func places(_ subviews: Subviews, in width: CGFloat?) -> Places {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width.rounded(.up) }
        let whole = ideal[0] + Self.gap + ideal[1]
        guard let width, width.isFinite else {
            return Places(
                label: ProposedViewSize(width: ideal[0], height: nil),
                value: ProposedViewSize(width: ideal[1], height: nil), ideal: whole)
        }
        let beside = width - Self.gap - ideal[1]
        let label = min(ideal[0], max(beside, wraps ? width * Self.labelShare : 0))
        return Places(
            label: ProposedViewSize(width: label, height: nil),
            value: ProposedViewSize(width: max(min(ideal[1], width - Self.gap - label), 0), height: nil), ideal: whole)
    }

    /// How far the baseline is from the top, and the room for both.
    private func metrics(_ subviews: Subviews, _ places: Places) -> (baseline: CGFloat, height: CGFloat) {
        let sizes = [subviews[0].dimensions(in: places.label), subviews[1].dimensions(in: places.value)]
        let baseline = sizes.map { $0[.firstTextBaseline] }.max() ?? 0
        return (baseline, sizes.map { baseline - $0[.firstTextBaseline] + $0.height }.max() ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let places = places(subviews, in: proposal.width)
        return CGSize(width: proposal.width ?? places.ideal, height: metrics(subviews, places).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let places = places(subviews, in: bounds.width)
        let baseline = bounds.minY + metrics(subviews, places).baseline
        let label = subviews[0].dimensions(in: places.label)
        let value = subviews[1].dimensions(in: places.value)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: baseline - label[.firstTextBaseline]), proposal: places.label)
        subviews[1].place(
            at: CGPoint(x: bounds.maxX - value.width, y: baseline - value[.firstTextBaseline]), proposal: places.value)
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline, subviews.count == 2 else { return nil }
        return bounds.minY + metrics(subviews, places(subviews, in: bounds.width)).baseline
    }
}

/// The dot that ties a label to its colour in a ring, bar or graph.
public struct SeriesDot: View {
    private let color: Color

    /// Creates a dot in `color`.
    public init(color: Color) {
        self.color = color
    }

    /// The dot.
    public var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
}

/// The small chevron after something that opens: down, up while it is open, or right for something
/// that leads elsewhere.
struct RowChevron: View {
    enum Direction: Double {
        case down = 0
        case right = -90
        case up = 180  // swiftlint:disable:this identifier_name
    }

    /// The clear space at each side of the chevron itself.
    static let margin: CGFloat = 2

    var direction = Direction.down

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(direction.rawValue))
            .accessibilityHidden(true)
    }
}

/// A symbol of a dropdown, in a row or on a button: one of Gauge's own or an SF Symbol. In a row it is
/// solid and stands in the middle of a column ``column`` points wide; a button has the SF Symbol's outline,
/// as macOS's toolbars do.
struct DropdownSymbol: View {
    let name: String
    var isButton = false

    /// The width of the column of symbols: that of the widest one.
    static let column: CGFloat = 17

    /// The clear space a button's symbol has at each side of its frame, to half a point.
    static func margin(of name: String) -> CGFloat { GaugeIcon.isGaugeIcon(name) ? 0 : 1.75 }

    var body: some View {
        if !isButton {
            GaugeSymbol(name).frame(width: Self.column)
        } else if GaugeIcon.isGaugeIcon(name) {
            // An even width, as the button around it has, so it starts on a whole point.
            GaugeSymbol(name).frame(width: 18, alignment: .leading)
        } else {
            // At the size of text, so SF Symbols keep their own proportions.
            Image(systemName: name).font(.system(size: 14))
        }
    }
}
