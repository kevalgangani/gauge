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
    @Entry var isSummaryDetail = false
}

/// A dropdown's headline reading as the Combined dropdown shows it beside the module's name:
/// the same value the dropdown's overview (and usually the menu bar item) shows, so the two never
/// disagree. ``DropdownHeader`` publishes it through ``DropdownHeadlineKey``.
public struct DropdownHeadline: Equatable, Sendable {
    /// One value of the reading, such as "56%" or the network download rate.
    public struct Part: Equatable, Sendable {
        /// The SF Symbol drawn before the value, for example "arrow.down"; `nil` for none.
        public let symbol: String?
        /// The formatted value with its unit, for example "56%" or "1,350 rpm".
        public let text: String
    }

    /// The values, left to right.
    public let parts: [Part]

    /// The reading of a header with one value: `value` followed by `unit`, with a space before a
    /// unit that is a word ("1,350 rpm") and none before a sign ("56%", "49°C"). `nil` without a value.
    static func single(value: String?, unit: String?) -> DropdownHeadline? {
        guard let value else { return nil }
        guard let unit, !unit.isEmpty else { return DropdownHeadline(parts: [Part(symbol: nil, text: value)]) }
        let spaced = unit.first.map { $0.isLetter } ?? false
        return DropdownHeadline(parts: [Part(symbol: nil, text: value + (spaced ? " " : "") + unit)])
    }

    /// The reading of a header with stacked values, such as network ↓ and ↑.
    static func stacked(_ rows: [DropdownHeader.StackedValue]) -> DropdownHeadline? {
        rows.isEmpty ? nil : DropdownHeadline(parts: rows.map { Part(symbol: $0.symbol, text: $0.value) })
    }

    /// The reading as one string, for VoiceOver.
    public var spokenText: String { parts.map(\.text).joined(separator: ", ") }
}

/// Carries the ``DropdownHeadline`` of a dropdown drawn as a summary up to the Combined dropdown.
public struct DropdownHeadlineKey: PreferenceKey {
    /// No reading.
    public static var defaultValue: DropdownHeadline? { nil }

    /// The first reading published wins; a summary holds one header.
    public static func reduce(value: inout DropdownHeadline?, nextValue: () -> DropdownHeadline?) {
        if value == nil { value = nextValue() }
    }
}
