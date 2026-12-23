import GaugeCore
import GaugeUI
import Observation
import SwiftUI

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

/// A module with one item, "level", warning above 90% with a 5 point margin, that counts how
/// often it was started and stopped.
@MainActor
final class LevelFeature: Feature {
    static let id: FeatureID = "level"
    static let displayName: LocalizedStringResource = "Level"
    static let symbolName = "circle"
    static let itemID = "level"

    let isAvailable = true
    let level: Level
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(value: Double?) {
        level = Level(value)
    }

    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: Self.itemID, title: Self.displayName, caption: Self.displayName, symbolName: Self.symbolName,
            tint: .gray, defaultEnabled: true,
            warningRule: WarningRule(
                comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true,
                margin: 0.05),
            formatThreshold: { Formatters.percent($0) },
            reading: { [level] in
                MenuBarReading(
                    valueText: level.value.map { Formatters.percent($0) }, fraction: level.value,
                    warningValue: level.value, warningApplies: level.applies)
            })
        return [item]
    }

    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// Waits up to two seconds, letting the run loop turn, for `condition` to hold.
@MainActor
func settles(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(2)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}
