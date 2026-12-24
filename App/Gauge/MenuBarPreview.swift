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

/// Gauge's part of the menu bar in a strip: as it is, or as it would be.
struct MenuBarStrip: View {
    private let model: SettingsModel
    private let instances: [MenuBarInstance]
    private let combinedEntries: [CombinedLabelEntry]
    private let isHighlighted: ((MenuBarInstance) -> Bool)?

    /// The menu bar as it is, at the end of the strip, as on the screen. The items a page is about
    /// stand out and the others are dimmed. It fills a section of a grouped form, whose card it covers.
    init(model: SettingsModel, isHighlighted: @escaping (MenuBarInstance) -> Bool) {
        self.model = model
        self.instances = model.instances
        self.combinedEntries = model.combined.labelEntries
        self.isHighlighted = isHighlighted
    }

    /// The menu bar with `instances`, in the middle, all alike; `combinedEntries` are Combined's.
    init(model: SettingsModel, instances: [MenuBarInstance], combinedEntries: [CombinedLabelEntry]) {
        self.model = model
        self.instances = instances
        self.combinedEntries = combinedEntries
        self.isHighlighted = nil
    }

    var body: some View {
        MenuBarStripFrame(alignment: isHighlighted == nil ? .center : .trailing) {
            ForEach(instances.filter(\.isShown)) { instance in
                content(instance).modifier(MenuBarStripItem(isHighlighted: isHighlighted?(instance)))
            }
        }
        // The list below says the same.
        .accessibilityHidden(true)
    }

    @ViewBuilder private func content(_ instance: MenuBarInstance) -> some View {
        if let item = instance.item {
            let saved = item.options(in: model.settings, instanceID: instance.id)
            LiveMenuBarLabel(
                item: item, options: model.options(instanceID: instance.id) ?? saved, followsStyleOverride: true)
        } else if instance.isCombined {
            CombinedMenuBarLabel(entries: combinedEntries, followsStyleOverride: true)
        } else {
            Color.clear.frame(width: model.spacerWidth(id: instance.id).points, height: 1)
        }
    }
}

/// The strip itself: a piece of the menu bar with items at its end, or in the middle.
struct MenuBarStripFrame<Items: View>: View {
    var alignment = Alignment.trailing
    @ViewBuilder let items: Items

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.frame(maxWidth: .infinity, alignment: alignment)
            // Too many items run out at the leading end, like behind the notch. Without a least width
            // the frame would be as wide as they are.
            row.frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing).clipped()
        }
        .frame(minHeight: MenuBarStripItem.height)
        .background { DesktopBackdrop() }
    }

    private var row: some View {
        HStack(spacing: 6) { items }
            .fixedSize()
            .font(.system(size: MenuBarPreview.fontSize))
    }
}

/// An item in the strip.
struct MenuBarStripItem: ViewModifier {
    /// Whether the page is about it, which makes it stand out from the others; nil where all are alike.
    var isHighlighted: Bool?
    @Environment(\.colorScheme) private var colorScheme

    static let height: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 7)
            .frame(height: Self.height)
            .background {
                if isHighlighted == true {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.75))
                }
            }
            .opacity(isHighlighted == false ? 0.45 : 1)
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
