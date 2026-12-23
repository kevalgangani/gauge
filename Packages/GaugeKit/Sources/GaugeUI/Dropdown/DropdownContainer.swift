import AppKit
import SwiftUI

/// The frame of every dropdown: a 320 pt column with the header pinned above the sections.
///
/// The container is exactly as tall as its content until that would exceed
/// ``maxHeight(forVisibleHeight:menuItemCount:)``; past that the sections scroll under the
/// pinned header. The header and the sections are inset 14 pt from the edges; the sections
/// (``Tile``, ``OverviewSection``) bring the space above and below themselves.
/// Sizing is decided in a single layout pass, so the popover opens at its final height.
public struct DropdownContainer<Header: View, Content: View>: View {
    /// The popover's content width.
    public nonisolated static var width: CGFloat { 320 }

    /// The space at both sides of the header and the sections. A ``Tile``'s hairline crosses it.
    nonisolated static var inset: CGFloat { 14 }

    /// The size of the sections' text, a step below the title's.
    private nonisolated static var font: Font { .callout }

    /// Room kept free above and below the dropdown: the menu bar, the popover arrow, the
    /// separator above the menu items and a small margin.
    nonisolated static var reservedHeight: CGFloat { 36 }

    private let header: Header
    private let content: Content
    private let maxHeight: CGFloat?
    private let menuItemCount: Int?
    @Environment(\.dropdownVisibleHeight) private var visibleHeight
    @Environment(\.dropdownMenuItemCount) private var environmentMenuItemCount
    @Environment(\.isDropdownSummary) private var isSummary

    /// Creates a dropdown.
    ///
    /// - Parameters:
    ///   - maxHeight: The tallest the container may be; `nil` derives it with
    ///     ``maxHeight(forVisibleHeight:menuItemCount:)`` from the environment's
    ///     `dropdownVisibleHeight`, or from the main screen's visible height when that is unset.
    ///   - menuItemCount: How many ``MenuItemRow``s the app shows below the container;
    ///     `nil` reads the environment's `dropdownMenuItemCount`, or assumes 2 when that is unset.
    ///     Features leave it `nil`: the app counts its own items.
    ///   - header: Usually a ``DropdownHeader``.
    ///   - content: The sections, stacked vertically.
    public init(
        maxHeight: CGFloat? = nil, menuItemCount: Int? = nil, @ViewBuilder header: () -> Header,
        @ViewBuilder content: () -> Content
    ) {
        self.maxHeight = maxHeight
        self.menuItemCount = menuItemCount
        self.header = header()
        self.content = content()
    }

    /// The tallest the container may be on a screen whose visible height is `visibleHeight`,
    /// leaving room for the menu bar, the popover arrow and `menuItemCount` menu items below
    /// it; never below 200 pt.
    public nonisolated static func maxHeight(forVisibleHeight visibleHeight: CGFloat, menuItemCount: Int) -> CGFloat {
        let menuItems = CGFloat(max(menuItemCount, 0)) * MenuItemRow.rowHeight
        return max(visibleHeight - reservedHeight - menuItems, 200)
    }

    private var resolvedMaxHeight: CGFloat {
        maxHeight
            ?? Self.maxHeight(
                forVisibleHeight: visibleHeight ?? NSScreen.main?.visibleFrame.height ?? 800,
                menuItemCount: menuItemCount ?? environmentMenuItemCount ?? 2)
    }

    /// The dropdown; in a summary (`\.isDropdownSummary`) only its sections, without the header.
    @ViewBuilder public var body: some View {
        if isSummary {
            // Inside another dropdown, which insets it already. The header isn't drawn, but stays
            // behind the sections so its ``DropdownHeadlineKey`` reading reaches the Combined dropdown.
            VStack(spacing: 0) { content }
                .font(Self.font)
                .background { header.hidden().accessibilityHidden(true) }
                .modifier(InlineBarColumn())
        } else {
            dropdown.modifier(InlineBarColumn())
        }
    }

    private var dropdown: some View {
        HeightCappedLayout(maxHeight: resolvedMaxHeight) {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, Self.inset)
                    .padding(.top, 9)
                    .padding(.bottom, 8)
                ViewThatFits(in: .vertical) {
                    sections
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) { sections }.modifier(ScrollsToOpenRow(proxy: proxy))
                    }
                }
            }
        }
        .frame(width: Self.width)
    }

    private var sections: some View {
        VStack(spacing: 0) {
            content
        }
        .font(Self.font)
        .padding(.horizontal, Self.inset)
        .coordinateSpace(.dropdownSections)
    }
}

/// Keeps a row the user opens in view. Rows near the end of a long dropdown would open out of sight.
private struct ScrollsToOpenRow: ViewModifier {
    let proxy: ScrollViewProxy
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Also when it appears: opening the row may be what made the dropdown scroll.
        content.onChange(of: selection?.openID, initial: true) { _, openID in
            guard let openID else { return }
            withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { proxy.scrollTo(openID) }
        }
    }
}

/// Lays out its single child within at most `maxHeight`, even when the parent proposes no
/// height (as `NSHostingController` does when sizing a popover to its ideal size).
///
/// The child keeps its own height when that is smaller, so the popover is never taller than
/// its content; `ViewThatFits` inside the child switches to scrolling when it isn't.
struct HeightCappedLayout: Layout {
    let maxHeight: CGFloat

    private func cappedProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(proposal.height ?? maxHeight, maxHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(cappedProposal(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
