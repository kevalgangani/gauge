import Foundation
import GaugeCore
import GaugeUI

/// What an alert is about: what clicking its notification opens.
struct AlertTarget: Equatable {
    let featureID: FeatureID
    let itemID: String

    init(featureID: FeatureID, itemID: String) {
        self.featureID = featureID
        self.itemID = itemID
    }

    /// Reads a target back from a notification; nil if it isn't one of Gauge's alerts.
    init?(userInfo: [AnyHashable: Any]) {
        guard let feature = userInfo[Self.featureKey] as? String, let item = userInfo[Self.itemKey] as? String
        else { return nil }
        self.init(featureID: FeatureID(rawValue: feature), itemID: item)
    }

    /// The target as a notification carries it, also across launches: don't change the keys.
    var userInfo: [String: String] { [Self.featureKey: featureID.rawValue, Self.itemKey: itemID] }

    private static let featureKey = "feature"
    private static let itemKey = "item"
}

/// One alert, ready to show.
struct AlertNotification: Equatable {
    let target: AlertTarget
    /// What and how much, for example "CPU at 96%".
    let title: String
    /// Why, for example "Above your 90% limit for 30 seconds."
    let body: String

    init(target: AlertTarget, title: String, body: String) {
        self.target = target
        self.title = title
        self.body = body
    }

    /// The alert of `item`, whose `reading` stayed past `limit` for ``AlertCountdown/holdTime``.
    ///
    /// The value is the one the limit is compared with, in the limit's own format, rather than the
    /// text in the menu bar, which may show something else, such as a fan's speed or the time left.
    @MainActor
    init(item: MenuBarItem, featureID: FeatureID, reading: MenuBarReading, rule: WarningRule, limit: Double) {
        let name = String(localized: item.title)
        let limitText = item.formatThreshold(limit)
        let value = rule.hasAdjustableThreshold ? reading.warningValue.map(item.formatThreshold) : reading.valueText
        let body =
            switch (rule.hasAdjustableThreshold, rule.comparison) {
            case (true, .above): String(localized: "Above your \(limitText) limit for 30 seconds.")
            case (true, .below): String(localized: "Below your \(limitText) limit for 30 seconds.")
            case (false, _): item.alertReason.map { String(localized: $0) } ?? ""
            }
        self.init(
            target: AlertTarget(featureID: featureID, itemID: item.id),
            title: value.map { String(localized: "\(name) at \($0)") } ?? name, body: body)
    }
}
