import Observation
import SwiftUI

/// Which row of a dropdown is open; one at a time. ``SectionedDropdown`` owns it.
@MainActor
@Observable
public final class DisclosureSelection {
    /// The open row's id; nil when all are closed.
    public private(set) var openID: String? {
        didSet { openContent = nil }
    }
    /// What the open row showed last, for a list whose rows come and go. It lives here because the
    /// state of a section is lost when the dropdown starts or stops scrolling.
    @ObservationIgnored var openContent: Any?

    /// Creates a selection, with a row already open for a picture or a preview.
    public init(openID: String? = nil) {
        self.openID = openID
    }

    /// Opens the row `id` and closes any other, or closes it when it is open.
    public func toggle(_ id: String) {
        openID = openID == id ? nil : id
    }

    /// Closes the open row.
    public func close() {
        openID = nil
    }
}

extension EnvironmentValues {
    /// Which ``DisclosureRow`` is open. ``SectionedDropdown`` sets it, unless it is set from outside;
    /// without it rows can't open.
    @Entry public var disclosureSelection: DisclosureSelection?
}

/// How a row opens and closes: as long as, and on the same curve as, the dropdown's own resize, so
/// the two move together.
public enum DisclosureMotion {
    /// How long it takes, in seconds. The app resizes the popover in the same time.
    public static let duration = 0.25

    /// The animation; nil, so instant, with Reduce Motion.
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration)
    }
}

/// The room in an open row's background.
enum OpenRow {
    /// Above the row's own line and below its detail.
    static let inset: CGFloat = 9
    /// Between the two.
    static let spacing: CGFloat = 6
}

/// A row that opens in place to show more, with a chevron after its label.
///
/// Open, the row and its detail share a light background that reaches past the text without moving
/// it. The header line is one button, which VoiceOver reads as "Expanded" or "Collapsed"; the
/// detail's own buttons aren't part of it.
public struct DisclosureRow<Label: View, Trailing: View, Detail: View>: View {
    private let id: String
    private let canOpen: Bool
    private let trailingHasControls: Bool
    private let wraps: Bool
    private let label: Label
    private let trailing: Trailing
    private let detail: Detail
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - id: Tells the rows of one dropdown apart, across all its sections.
    ///   - canOpen: Whether there is more to show; `false` leaves a plain row without a chevron.
    ///   - trailingHasControls: Whether `trailing` holds something to click or drag, such as a
    ///     slider. The button then covers only the label.
    ///   - wraps: Whether a value too long for the line takes a second one, as an IPv6 address does. The
    ///     label stays whole for longer then.
    ///   - label: The label at the left edge.
    ///   - trailing: What stands at the right edge, in the type of a ``ValueRow``'s value. For a plain
    ///     value pass the text itself, so a missing one is read properly.
    ///   - detail: What opening the row shows, in smaller type.
    public init(
        id: String, canOpen: Bool = true, trailingHasControls: Bool = false, wraps: Bool = false,
        @ViewBuilder label: () -> Label, @ViewBuilder trailing: () -> Trailing, @ViewBuilder detail: () -> Detail
    ) {
        self.id = id
        self.wraps = wraps
        self.canOpen = canOpen
        self.trailingHasControls = trailingHasControls
        self.label = label()
        self.trailing = trailing()
        self.detail = detail()
    }

    private var isOpenable: Bool { canOpen && selection != nil }
    private var lines: Int { wraps ? 2 : 1 }
    private var isOpen: Bool { isOpenable && selection?.openID == id }
    /// More room above the line of an open row, so its background has as much there as below the detail.
    /// It is part of the button.
    private var roomAbove: CGFloat { isOpen ? OpenRow.inset - RowOutset.vertical : 0 }

    /// The row.
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // Always there and clipped, so the detail slides out from under the header line.
            VStack(alignment: .leading, spacing: 0) {
                if isOpen {
                    detail
                        .font(.subheadline)
                        .environment(\.isQuietRow, true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RowOutset.horizontal)
                        .padding(.top, OpenRow.spacing)
                        .padding(.bottom, OpenRow.inset)
                        .transition(.move(edge: .top))
                }
            }
            .clipped()
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quinary).opacity(isOpen ? 1 : 0)
        }
        // The background reaches past the text, which stays in line with that of other rows.
        .padding(.horizontal, -RowOutset.horizontal)
        .padding(.top, -RowOutset.vertical)
        // The next row keeps its distance from an open row's background.
        .padding(.bottom, isOpen ? 0 : -RowOutset.vertical)
        .id(id)
    }

    @ViewBuilder private var header: some View {
        if trailingHasControls {
            HStack(spacing: 8) {
                if isOpenable {
                    button { wideLabelLine }
                } else {
                    wideLabelLine
                }
                trailing.rowValueStyle(lines: lines)
                    .padding(.trailing, RowOutset.horizontal)
                    .padding(.top, roomAbove)
            }
        } else if isOpenable {
            button { line }
        } else {
            line.accessibilityElement(children: .combine)
        }
    }

    private var line: some View {
        RowLineLayout(wraps: wraps) {
            labelLine
            trailing.rowValueStyle(lines: lines)
        }
        .padding(.horizontal, RowOutset.horizontal)
        .padding(.top, roomAbove)
    }

    private var labelLine: some View {
        NameAndChevronLayout {
            label.lineLimit(1)
            if isOpenable { RowChevron(direction: isOpen ? .up : .down) }
        }
        .padding(.vertical, RowOutset.vertical)
    }

    /// The label up to the controls beside it, so the button has no space next to it that does nothing.
    private var wideLabelLine: some View {
        HStack(spacing: 0) {
            labelLine
            Spacer(minLength: 0)
        }
        .padding(.leading, RowOutset.horizontal)
        .padding(.top, roomAbove)
    }

    private func button(@ViewBuilder _ line: () -> some View) -> some View {
        Button {
            withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { selection?.toggle(id) }
        } label: {
            // The space around the text reacts too, up to the next row's.
            line().contentShape(Rectangle().inset(by: -0.5))
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            isOpen ? Text("Expanded", bundle: .module) : Text("Collapsed", bundle: .module))
    }
}

extension DisclosureRow where Trailing == RowValue {
    /// Creates a row with a plain value, drawn and read like that of a ``ValueRow``: `nil` shows "—"
    /// and reads "No data", an empty text reads "Loading".
    ///
    /// With `isAway` the value says that something isn't there or is off, and is drawn quietly. The other
    /// parameters are those of ``init(id:canOpen:trailingHasControls:label:trailing:detail:)``.
    public init(
        id: String, canOpen: Bool = true, wraps: Bool = false, trailing value: String?, isAway: Bool = false,
        @ViewBuilder label: () -> Label, @ViewBuilder detail: () -> Detail
    ) {
        self.init(
            id: id, canOpen: canOpen, wraps: wraps, label: label,
            trailing: { RowValue(text: value, lines: wraps ? 2 : 1, isAway: isAway) },
            detail: detail)
    }
}

/// What stands at the right edge of a ``DisclosureRow`` without a value: nothing, to see or to hear.
public struct NoRowValue: View {
    /// Takes no room.
    public var body: some View { Color.clear.frame(width: 0, height: 0) }
}

extension DisclosureRow where Trailing == NoRowValue {
    /// Creates a row without a value, such as one that lists more of something.
    ///
    /// The other parameters are those of
    /// ``init(id:canOpen:trailingHasControls:wraps:label:trailing:detail:)``.
    public init(id: String, canOpen: Bool = true, @ViewBuilder label: () -> Label, @ViewBuilder detail: () -> Detail) {
        self.init(id: id, canOpen: canOpen, label: label, trailing: { NoRowValue() }, detail: detail)
    }
}

extension HorizontalAlignment {
    private enum NameEnd: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.trailing] }
    }

    /// Where the name in a row's label ends: at the label's end unless ``SwiftUICore/View/rowName()``
    /// marks a part of it.
    fileprivate static let nameEnd = HorizontalAlignment(NameEnd.self)
}

extension View {
    /// Marks the name in the label of a ``DisclosureRow``, for a label with another line under it. The
    /// chevron then stands behind the name and not behind the longer line.
    public func rowName() -> some View { alignmentGuide(.nameEnd) { $0[.trailing] } }
}

/// Puts the chevron, if there is one, right behind the name in the label.
private struct NameAndChevronLayout: Layout {
    private static let gap: CGFloat = 5

    private struct Places {
        let label: ProposedViewSize
        let chevron: CGPoint
        let size: CGSize
    }

    private func places(_ subviews: Subviews, in width: CGFloat?) -> Places {
        guard let label = subviews.first else { return Places(label: .unspecified, chevron: .zero, size: .zero) }
        let width = width ?? .infinity
        let wide = ProposedViewSize(width: width, height: nil)
        guard subviews.count > 1 else {
            return Places(label: wide, chevron: .zero, size: label.sizeThatFits(wide))
        }
        let chevron = subviews[1].dimensions(in: .unspecified)
        let needed = Self.gap + chevron.width
        // A name that fills the line gives way; a line under it may use all of it.
        let isRoom = label.dimensions(in: wide)[.nameEnd] + needed <= width
        let proposal = isRoom ? wide : ProposedViewSize(width: max(width - needed, 0), height: nil)
        let size = label.dimensions(in: proposal)
        let place = CGPoint(
            x: size[.nameEnd] + Self.gap, y: size[.firstTextBaseline] - chevron[.firstTextBaseline])
        return Places(
            label: proposal, chevron: place,
            size: CGSize(
                width: max(size.width, place.x + chevron.width), height: max(size.height, place.y + chevron.height)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(subviews, in: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = places(subviews, in: bounds.width)
        subviews.first?.place(at: bounds.origin, proposal: places.label)
        guard subviews.count > 1 else { return }
        subviews[1].place(
            at: CGPoint(x: bounds.minX + places.chevron.x, y: bounds.minY + places.chevron.y), proposal: .unspecified)
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline, let label = subviews.first else { return nil }
        return bounds.minY + label.dimensions(in: places(subviews, in: bounds.width).label)[.firstTextBaseline]
    }
}
