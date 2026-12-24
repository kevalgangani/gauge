import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Sizes shared by the menu bar previews in Settings.
enum MenuBarPreview {
    /// Corner radius of the preview tiles.
    static let cornerRadius: CGFloat = 7
    /// Point size of menu bar text and symbols in the previews: the system menu bar font's size.
    static var fontSize: CGFloat { NSFont.menuBarFont(ofSize: 0).pointSize }
}

/// Gauge's part of the menu bar as it looks now, at the right end of a strip, as on the screen.
/// The items a page is about stand out and the others are dimmed.
///
/// It fills a section of a grouped form, whose card it covers.
struct MenuBarStrip: View {
    let model: SettingsModel
    /// Whether the page is about an item.
    let isHighlighted: (MenuBarInstance) -> Bool

    init(model: SettingsModel, isHighlighted: @escaping (MenuBarInstance) -> Bool) {
        self.model = model
        self.isHighlighted = isHighlighted
    }

    var body: some View {
        MenuBarStripFrame {
            ForEach(model.instances.filter(\.isShown)) { instance in
                let isHighlighted = isHighlighted(instance)
                content(instance)
                    .modifier(MenuBarStripItem(isHighlighted: isHighlighted))
            }
        }
        // The list below says the same.
        .accessibilityHidden(true)
    }

    @ViewBuilder private func content(_ instance: MenuBarInstance) -> some View {
        if let item = instance.item, let options = model.options(instanceID: instance.id) {
            LiveMenuBarLabel(item: item, options: options, followsStyleOverride: true)
        } else if instance.isCombined {
            CombinedMenuBarLabel(entries: model.combined.labelEntries, followsStyleOverride: true)
        } else {
            Color.clear.frame(width: model.spacerWidth(id: instance.id).points, height: 1)
        }
    }
}

/// The strip itself: a piece of the menu bar with items at its right end.
struct MenuBarStripFrame<Items: View>: View {
    @ViewBuilder let items: Items

    var body: some View {
        HStack(spacing: 6) { items }
            .fixedSize()
            .font(.system(size: MenuBarPreview.fontSize))
            .frame(maxWidth: .infinity, minHeight: MenuBarStripItem.height, alignment: .trailing)
            // Too many items run out at the left, like behind the notch.
            .clipped()
            .background { DesktopBackdrop() }
    }
}

/// An item in the strip, which stands out when the page is about it.
struct MenuBarStripItem: ViewModifier {
    var isHighlighted = true
    @Environment(\.colorScheme) private var colorScheme

    static let height: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 7)
            .frame(height: Self.height)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.75))
                }
            }
            .opacity(isHighlighted ? 1 : 0.45)
    }
}

/// A piece of an imagined desktop behind a preview. It fills the card of the form section the
/// preview is alone in: it is drawn past the row's own edges, where the card cuts it off.
struct DesktopBackdrop: View {
    var body: some View {
        ZStack {
            Color.gray.opacity(0.14)
            Color.cyan.opacity(0.14)
        }
        .padding(-40)
    }
}

extension View {
    /// A rounded stand-in for the menu bar behind a label: a semantic fill that stays
    /// visible in a grouped form in light and dark mode.
    func menuBarSurface() -> some View {
        background(
            .fill.tertiary,
            in: RoundedRectangle(cornerRadius: MenuBarPreview.cornerRadius, style: .continuous))
    }
}
