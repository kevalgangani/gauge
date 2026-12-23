import Foundation
import GaugeCore

/// One tile of a style grid in Settings: a menu bar item in one of its styles.
public struct StyleChoice: Identifiable, Sendable {
    /// The ``MenuBarItem/id`` of the item the tile shows.
    public let itemID: String
    /// The style the tile shows it in.
    public let style: MenuBarStyle
    /// The tile's name.
    public let name: LocalizedStringResource

    /// Creates a choice.
    public init(itemID: String, style: MenuBarStyle, name: LocalizedStringResource) {
        self.itemID = itemID
        self.style = style
        self.name = name
    }

    /// `"<item id>:<style raw value>"`.
    public var id: String { "\(itemID):\(style.rawValue)" }
}

/// Which tiles a style grid lists.
///
/// An item can be presented under another one (``MenuBarItem/presentedUnder``): Settings lists
/// only the other one, whose grid ends with this one's styles. Both stay items of their own, so
/// nothing saved changes.
@MainActor
public enum StyleChoices {
    /// The items Settings lists: those not presented under another one.
    public static func listed(_ items: [MenuBarItem]) -> [MenuBarItem] {
        items.filter { $0.presentedUnder == nil }
    }

    /// The tiles of `item`'s grid: its own styles, then those of the `items` presented under it.
    public static func choices(for item: MenuBarItem, among items: [MenuBarItem]) -> [StyleChoice] {
        ([item] + items.filter { $0.presentedUnder == item.id }).flatMap { shown in
            shown.supportedStyles.filter { shown.offeredStyle($0) == $0 }.map { style in
                StyleChoice(itemID: shown.id, style: style, name: shown.styleNames[style] ?? style.displayName)
            }
        }
    }

    /// The tile among `choices` that looks like the item `itemID` of `items` saved with `style`,
    /// or nil when none does. `itemID` is an item's id, not an instance's.
    public static func selected(
        itemID: String, style: MenuBarStyle, in choices: [StyleChoice], items: [MenuBarItem]
    ) -> StyleChoice? {
        guard let item = items.first(where: { $0.id == itemID }) else { return nil }
        let shown = item.offeredStyle(item.resolvedStyle(style))
        return choices.first { $0.itemID == itemID && $0.style == shown }
    }
}

extension MenuBarItem {
    /// The style Settings offers for `style`: the one it is drawn like, when the item has that
    /// one, or itself.
    fileprivate func offeredStyle(_ style: MenuBarStyle) -> MenuBarStyle {
        guard let lookalike = sameDrawing[style], supportedStyles.contains(lookalike) else { return style }
        return lookalike
    }
}
