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
    /// Whether a row is part of what an open ``DisclosureRow`` shows, under its own line.
    @Entry var isDisclosureDetail = false
}

/// How a row opens and closes: as long as, and on the same curve as, the dropdown's own resize, so
/// the two move together.
enum DisclosureMotion {
    /// The animation; nil, so instant, with Reduce Motion.
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.25)
    }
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
    ///   - label: The label at the left edge.
    ///   - trailing: The value at the right edge, drawn as in a ``ValueRow``.
    ///   - detail: What opening the row shows, in smaller type.
    public init(
        id: String, canOpen: Bool = true, trailingHasControls: Bool = false, @ViewBuilder label: () -> Label,
        @ViewBuilder trailing: () -> Trailing, @ViewBuilder detail: () -> Detail
    ) {
        self.id = id
        self.canOpen = canOpen
        self.trailingHasControls = trailingHasControls
        self.label = label()
        self.trailing = trailing()
        self.detail = detail()
    }

    private var isOpenable: Bool { canOpen && selection != nil }
    private var isOpen: Bool { isOpenable && selection?.openID == id }

    /// The row.
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.vertical, RowOutset.vertical)
            // Always there and clipped, so the detail slides out from under the header line.
            VStack(alignment: .leading, spacing: 0) {
                if isOpen {
                    detail
                        .font(.subheadline)
                        .environment(\.isDisclosureDetail, true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, RowOutset.vertical)
                        .padding(.bottom, 9)
                        .transition(.move(edge: .top))
                }
            }
            .clipped()
        }
        .padding(.horizontal, RowOutset.horizontal)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quinary).opacity(isOpen ? 1 : 0)
        }
        .padding(.horizontal, -RowOutset.horizontal)
        .padding(.top, -RowOutset.vertical)
        // The next row keeps its distance from an open row's background.
        .padding(.bottom, isOpen ? 0 : -RowOutset.vertical)
        .id(id)
    }

    @ViewBuilder private var header: some View {
        if !isOpenable {
            line(hasChevron: false) { value }.accessibilityElement(children: trailingHasControls ? .contain : .combine)
        } else if trailingHasControls {
            HStack(spacing: 8) {
                button { line(hasChevron: true) { EmptyView() } }
                trailing
            }
        } else {
            button { line(hasChevron: true) { value } }
        }
    }

    private var value: some View { trailing.dropdownValue().layoutPriority(1) }

    private func line(hasChevron: Bool, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            label.lineLimit(1)
            if hasChevron {
                RowChevron(isUp: isOpen)
            }
            Spacer(minLength: 3)
            trailing()
        }
        .contentShape(.rect)
    }

    private func button(@ViewBuilder _ line: () -> some View) -> some View {
        Button {
            withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { selection?.toggle(id) }
        } label: {
            line()
        }
        .buttonStyle(.plain)
        .accessibilityValue(
            isOpen ? Text("Expanded", bundle: .module) : Text("Collapsed", bundle: .module))
    }
}

/// The small chevron after something that opens; it turns over while it is open.
struct RowChevron: View {
    var isUp = false

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isUp ? 180 : 0))
            .accessibilityHidden(true)
    }
}
