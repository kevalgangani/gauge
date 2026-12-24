import SwiftUI

/// A dropdown drawn as a summary block of the Combined dropdown: its overview, or the first shown
/// section of one without, and no header.
///
/// The Combined dropdown sets `\.isDropdownSummary` on ``Feature/combinedSummary``; a detail view
/// passes its visible tiles through ``tiles(_:isSummary:)``, ``DropdownContainer`` leaves out
/// the header, the insets and the scrolling, ``Tile`` its hairline, and ``OverviewSection`` and
/// ``RingView`` are smaller.
public enum DropdownSummary {
    /// `tiles` as the dropdown shows them: all of them, or only the first in a summary.
    public static func tiles<Tile>(_ tiles: [Tile], isSummary: Bool) -> [Tile] {
        isSummary ? Array(tiles.prefix(1)) : tiles
    }
}

extension EnvironmentValues {
    /// Whether the dropdown is drawn as a summary block of the Combined dropdown.
    @Entry public var isDropdownSummary = false
    /// Whether a summary draws what it adds once its block is opened instead of the overview: the
    /// sections marked ``DropdownSection/isInCombined``. Set together with `isDropdownSummary`.
    @Entry public var isSummaryDetail = false
    /// Whether the header of a summary is kept, unseen, for its value (``DropdownHeadlineKey``).
    @Entry var keepsHeaderInSummary = false
}

/// Carries the value of a ``DropdownHeader`` to the Combined dropdown, which shows it beside the name of a
/// module without an overview, such as "2 devices" for Bluetooth.
public struct DropdownHeadlineKey: PreferenceKey {
    /// No value.
    public static var defaultValue: String? { nil }

    /// The first value published wins; a summary holds one header.
    public static func reduce(value: inout String?, nextValue: () -> String?) {
        if value == nil { value = nextValue() }
    }
}
