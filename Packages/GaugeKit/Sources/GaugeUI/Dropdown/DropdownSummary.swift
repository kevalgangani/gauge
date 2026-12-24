import SwiftUI

extension EnvironmentValues {
    /// Whether the dropdown is drawn as a summary block of the Combined dropdown: its overview, or the
    /// first shown section of one without.
    ///
    /// The Combined dropdown sets it on ``Feature/combinedSummary``. ``SectionedDropdown`` then draws only
    /// that section, ``DropdownContainer`` leaves out the header, the insets and the scrolling, ``Tile``
    /// its hairline, and ``OverviewSection`` and ``RingView`` are smaller.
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
