import Foundation
import GaugeCore
import GaugeUI
import Observation
import SwiftUI

@testable import Gauge

// Fakes shared by the warning and alert tests.

/// A value tests move by hand; nil is a missing reading.
@MainActor
@Observable
final class Level {
    var value: Double?
    /// False while the item's rule has nothing to warn about, like a battery plugged in.
    var applies = true
    init(_ value: Double?) { self.value = value }
}

/// A module whose items all follow one ``Level`` unless given their own, by default one item,
/// "level", warning above 90% with a 5 point margin. It counts how often it was started and
/// stopped, and has a value for history on every call.
@MainActor
final class LevelFeature: Feature {
    static let id: FeatureID = "level"
    static let displayName: LocalizedStringResource = "Level"
    static let symbolName = "circle"
    static let itemID = "level"
    static let percentRule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true, margin: 0.05)

    let isAvailable = true
    let level: Level
    /// The items' ids; one that is taken out is gone, like a disk no longer chosen.
    var itemIDs = [itemID]
    /// Levels of single items, by id.
    var levels: [String: Level] = [:]
    /// Whether the items' hardware is connected.
    var isPresent = true
    var rule = percentRule
    var format: @Sendable (Double) -> String = { Formatters.percent($0) }
    var alertReason: LocalizedStringResource?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    /// How often its options were asked for, which only its page in Settings does.
    private(set) var settingsViewReads = 0

    init(value: Double?) {
        level = Level(value)
    }

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            let level = levels[id] ?? level
            return MenuBarItem(
                id: id, title: LocalizedStringResource(stringLiteral: id.capitalized), caption: Self.displayName,
                symbolName: Self.symbolName, tint: .gray, defaultEnabled: true, warningRule: rule,
                alertReason: alertReason, formatThreshold: format, isPresent: isPresent,
                reading: {
                    MenuBarReading(
                        valueText: level.value.map { "\($0) shown" }, fraction: level.value,
                        warningValue: level.applies ? level.value : nil, warningApplies: level.applies)
                })
        }
    }

    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
    var settingsView: AnyView? {
        settingsViewReads += 1
        return nil
    }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() {}
    func detailDidClose() {}
    func historyValues() -> [HistoryValue] { [HistoryValue("level", level.value ?? 0)] }
}

/// Keeps alerts instead of showing them, and answers for macOS as told.
@MainActor
final class FakeAlertNotifier: AlertNotifying {
    var onOpen: (@MainActor (AlertTarget) -> Void)?
    var status = AlertPermissionStatus.allowed
    /// What the user answers when asked.
    var answer = AlertPermissionStatus.allowed
    /// The alerts shown, oldest first.
    private(set) var shown: [AlertNotification] = []
    /// Alerts that couldn't be shown for want of the permission.
    private(set) var refusedCount = 0
    private(set) var startCount = 0
    private(set) var requestCount = 0

    func start() { startCount += 1 }

    func post(_ alert: AlertNotification) async -> Bool {
        guard status == .allowed else {
            refusedCount += 1
            return false
        }
        shown.append(alert)
        return true
    }

    func permissionStatus() async -> AlertPermissionStatus { status }
    func requestPermission() async -> AlertPermissionStatus {
        requestCount += 1
        status = answer
        return answer
    }
    func openNotificationSettings() {}
}

/// Two clocks tests move by hand.
@MainActor
final class FakeAlertClock {
    private(set) var now = AlertTime.now
    private(set) var date = Date.now

    func wait(_ duration: Duration) {
        now.awake += duration
        sleep(duration)
    }

    /// Time the Mac spends asleep.
    func sleep(_ duration: Duration) {
        now.total += duration
        date += duration / .seconds(1)
    }

    /// The Mac restarts and is off for `duration`: both clocks start over, and only the date
    /// tells how long it was.
    func restart(offFor duration: Duration) {
        now = AlertTime(awake: .now, total: .now)
        date += duration / .seconds(1)
    }
}
