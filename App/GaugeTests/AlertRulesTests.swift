import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import Gauge

/// Pins alerts for each kind of rule, what they say, and items that come and go.
@MainActor
@Suite(.serialized)
struct AlertRulesTests {
    private let harness = AlertHarness(suiteName: "test.gauge.AlertRulesTests")
    private var feature: LevelFeature { harness.feature }
    private var settings: SettingsStore { harness.settings }
    private var controller: StatusBarController { harness.controller }
    private var notifier: FakeAlertNotifier { harness.notifier }
    private var clock: FakeAlertClock { harness.clock }

    private func run(_ seconds: Int, at value: Double? = nil) async {
        await harness.run(seconds, at: value)
    }

    // MARK: - Rules

    /// A low battery on power is no alert, and plugging in counts as a return to normal.
    @Test func aBatteryAlertsOnlyOnBatteryPower() async {
        feature.rule = WarningRule(
            comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
            margin: 0.02)
        feature.level.applies = false
        await run(10 * 60, at: 0.18)
        #expect(notifier.shown.isEmpty)
        feature.level.applies = true
        await run(28)
        feature.level.applies = false
        await run(2)
        feature.level.applies = true
        await run(30)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.map(\.title) == ["Level at 18%"])
        #expect(notifier.shown.map(\.body) == ["Below your 20% limit for 30 seconds."])
    }

    /// An on/off rule has no limit to name: the item says what is wrong.
    @Test func anOnOffRuleSaysWhatIsWrong() async {
        feature.rule = .onOff(defaultEnabled: true)
        feature.alertReason = "It has been high for 30 seconds."
        await run(60, at: 0)
        #expect(notifier.shown.isEmpty)
        await run(32, at: 1)
        #expect(notifier.shown.map(\.title) == ["Level at 1.0 shown"])
        #expect(notifier.shown.map(\.body) == ["It has been high for 30 seconds."])
    }

    @Test func movingTheLimitWhilePastItRestartsTheTime() async {
        await run(20)
        settings.setWarningThreshold(0.85, itemID: "level")
        await run(30)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.map(\.body) == ["Above your 85% limit for 30 seconds."])
        // Still past it: another limit below the value is no news.
        settings.setWarningThreshold(0.8, itemID: "level")
        await run(60 * 60)
        #expect(notifier.shown.count == 1)
    }

    @Test func raisingTheLimitAboveTheValueEndsIt() async {
        await run(20)
        settings.setWarningThreshold(1, itemID: "level")
        await run(60 * 60)
        #expect(notifier.shown.isEmpty)
    }

    /// The text uses the user's unit, for the value as for the limit.
    @Test func temperaturesAreInTheUsersUnit() async {
        feature.rule = WarningRule(
            comparison: .above, range: 60...105, step: 1, defaultThreshold: 95, defaultEnabled: true, margin: 3)
        feature.format = { Formatters.temperature(celsius: $0, unit: .fahrenheit) }
        await run(32, at: 100)
        let value = Formatters.temperature(celsius: 100, unit: .fahrenheit)
        let limit = Formatters.temperature(celsius: 95, unit: .fahrenheit)
        #expect(value.contains("212") && limit.contains("203"))
        #expect(notifier.shown.map(\.title) == ["Level at \(value)"])
        #expect(notifier.shown.map(\.body) == ["Above your \(limit) limit for 30 seconds."])
    }

    // MARK: - Items

    @Test func severalAlertsAtOnceEachSendTheirOwn() async {
        feature.itemIDs = ["level", "other", "quiet"]
        feature.levels["other"] = Level(0.97)
        for id in ["other", "quiet"] { settings.setEnabled(false, itemID: id) }
        settings.setAlertEnabled(true, itemID: "other")
        controller.reload()
        await run(34)
        #expect(Set(notifier.shown.map(\.title)) == ["Level at 95%", "Other at 97%"])
        #expect(Set(notifier.shown.map(\.target.itemID)) == ["level", "other"])
        #expect(notifier.shown.count == 2)
    }

    /// An ejected disk or a device out of reach is not a return to normal, so it isn't
    /// announced again each time it comes back.
    @Test func anItemThatComesAndGoesAlertsOnce() async {
        await harness.sendFirst()
        for _ in 0..<3 {
            feature.isPresent = false
            feature.level.value = nil
            controller.reload()
            await run(20 * 60)
            feature.isPresent = true
            controller.reload()
            await run(60, at: 0.95)
        }
        #expect(notifier.shown.count == 1)
        #expect(feature.stopCount == 0)
    }

    /// One the user took out has no alert, although its setting is kept.
    @Test func anItemThatIsGoneSendsNothing() async {
        await run(20)
        feature.itemIDs = []
        controller.reload()
        await run(60)
        #expect(notifier.shown.isEmpty)
        feature.itemIDs = ["level"]
        controller.reload()
        await run(32)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.count == 1)
    }

    @Test func aModuleTurnedOffSendsNothing() async {
        await run(20)
        settings.setModuleEnabled(false, LevelFeature.id)
        controller.reload()
        await run(60 * 60)
        #expect(notifier.shown.isEmpty)
    }

    @Test func anAlertTurnedOffSendsNothing() async {
        await run(20)
        settings.setAlertEnabled(false, itemID: "level")
        controller.reload()
        await run(60 * 60)
        #expect(notifier.shown.isEmpty)
    }
}
