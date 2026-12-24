import AppKit
import GaugeUI
import SwiftUI

/// One item in a ``SideMenuController`` menu.
struct SideMenuItem: Identifiable {
    let id: String
    let title: String
    let isEnabled: Bool
    let action: @MainActor () -> Void
}

/// The side menu's geometry, as in a native menu.
enum SideMenuPlacement {
    /// The menu's padding around its items, the same on every side. A popover's bubble is
    /// at least about 60 points tall (room for its arrow and corners), so two 22-point items
    /// with this inset fill it exactly, with no space left over below them.
    static let inset: CGFloat = 8
    /// An item's height, as in a native menu.
    static let itemHeight: CGFloat = 22
    /// Space either side of an item's title, inside its highlight.
    static let itemPadding: CGFloat = 10
    /// The corner radius of an item's highlight.
    static let highlightRadius: CGFloat = 5
}

/// A small menu shown beside the dropdown after the pointer rests on a row, like a
/// submenu: a ``HoverPopoverController`` on the right of the dropdown when it fits, which
/// also closes after an item is chosen.
@MainActor
final class SideMenuController {
    /// Called when the menu appears or disappears, so the row can keep its highlight.
    var onVisibilityChange: ((Bool) -> Void)? {
        get { popover.onVisibilityChange }
        set { popover.onVisibilityChange = newValue }
    }

    private var items: [SideMenuItem] = []
    private lazy var popover = HoverPopoverController<SideMenuView> { [weak self] _ in
        guard let self else { return nil }
        return SideMenuView(items: items) { [weak self] item in
            item.action()
            self?.dismiss()
        }
    }

    var isVisible: Bool { popover.isVisible }

    /// The pointer entered or left the row, whose tracking view is `anchor`.
    func rowHovered(_ hovering: Bool, anchor: NSView, items: [SideMenuItem]) {
        if hovering { self.items = items }
        popover.anchorHovered(hovering, anchor: anchor)
    }

    /// Handles a key press in the app; returns whether the menu used it: Esc while it shows,
    /// so the first Esc closes it and the next reaches the dropdown, as with nested menus.
    func handleKeyDown(keyCode: UInt16) -> Bool {
        popover.handleKeyDown(keyCode: keyCode)
    }

    /// Closes the menu at once and gives the keyboard back to the dropdown.
    func dismiss() {
        popover.dismiss()
    }
}

/// The menu's look: the system menu font on the popover's own background, an accent
/// highlight on hover.
struct SideMenuView: View {
    let items: [SideMenuItem]
    let onChoose: (SideMenuItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                SideMenuRow(item: item) { onChoose(item) }
            }
        }
        .padding(SideMenuPlacement.inset)
        .fixedSize()
    }
}

private struct SideMenuRow: View {
    let item: SideMenuItem
    let onChoose: () -> Void

    @State private var isHovering = false

    private var isHighlighted: Bool { isHovering && item.isEnabled }

    var body: some View {
        Button(action: onChoose) {
            Text(verbatim: item.title)
                .font(.system(size: NSFont.menuFont(ofSize: 0).pointSize))
                .foregroundStyle(item.isEnabled ? (isHighlighted ? Color.white : Color.primary) : Color.secondary)
                .lineLimit(1)
                .padding(.horizontal, SideMenuPlacement.itemPadding)
                .frame(maxWidth: .infinity, minHeight: SideMenuPlacement.itemHeight, alignment: .leading)
                .background {
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: SideMenuPlacement.highlightRadius, style: .continuous)
                            .fill(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
        .background { HoverTracker { hovering, _ in isHovering = hovering } }
    }
}
