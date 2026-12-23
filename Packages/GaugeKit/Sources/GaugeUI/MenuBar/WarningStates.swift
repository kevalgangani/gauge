import GaugeCore
import Observation
import SwiftUI

/// Which menu bar items are past their warning limit, remembered from one reading to the
/// next so that a warning turns off only once the value is clearly back inside (see
/// ``WarningRule/margin``).
///
/// The app has one, shared through `\.warningStates` by every copy of an item, the Combined
/// item, Settings' previews and alerts, so they can't disagree. It says whether the value is
/// past the limit, whether or not the red warning is on.
///
/// Labels only read it while drawing; a new reading is recorded after the label was drawn.
/// Recording the same reading again changes nothing, so any number of copies may do it.
@MainActor
@Observable
public final class WarningStates {
    /// The limit each item is past, by item id; an item that isn't past its limit is left out.
    private var limits: [String: Double] = [:]

    /// Creates a memory in which no item is past its limit.
    public init() {}

    /// Whether the last reading of the item `itemID` was past `limit`. A limit that was moved
    /// since then starts afresh, so setting one the value doesn't reach clears the warning.
    public func isPast(_ limit: Double, itemID: String) -> Bool {
        limits[itemID] == limit
    }

    /// Takes a new reading of `item` and returns whether its value is past `limit`, or nil
    /// when the value is missing, which changes nothing. Don't call it while a view is drawn.
    @discardableResult
    public func record(_ reading: MenuBarReading, of item: MenuBarItem, limit: Double) -> Bool? {
        guard let rule = item.warningRule else { return nil }
        guard reading.warningApplies else {
            set(nil, itemID: item.id)
            return false
        }
        guard let value = reading.warningValue, value.isFinite else { return nil }
        let isPast = rule.isTriggered(
            value: value, threshold: limit, enabled: true, wasTriggered: isPast(limit, itemID: item.id))
        set(isPast ? limit : nil, itemID: item.id)
        return isPast
    }

    /// Forgets every item not in `itemIDs`: nothing shows those any more, so what was true of
    /// them says nothing about their next reading.
    public func keepOnly(_ itemIDs: Set<String>) {
        for id in limits.keys where !itemIDs.contains(id) { set(nil, itemID: id) }
    }

    /// Writes only a change, so views redraw only for one.
    private func set(_ limit: Double?, itemID: String) {
        if limits[itemID] != limit { limits[itemID] = limit }
    }
}

extension EnvironmentValues {
    /// The app's memory of which items are past their limit. The app sets it on the menu bar's
    /// labels and on Settings; without it, a label judges each reading on its own.
    @Entry public var warningStates: WarningStates?
}
