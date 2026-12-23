import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import Gauge

/// Pins when a notification is sent, with a clock moved by hand: after 30 seconds past the
/// limit, once, again only after a return to normal and 30 minutes, and never because of a
/// gap in the readings.
@MainActor
@Suite(.serialized)
struct AlertCenterTests {
    private let harness = AlertHarness(suiteName: "test.gauge.AlertCenterTests")
    private var feature: LevelFeature { harness.feature }
    private var settings: SettingsStore { harness.settings }
    private var controller: StatusBarController { harness.controller }
    private var notifier: FakeAlertNotifier { harness.notifier }
    private var clock: FakeAlertClock { harness.clock }

    private func run(_ seconds: Int, at value: Double? = nil) async {
        await harness.run(seconds, at: value)
    }

    // MARK: - When

    @Test func sendsOnceAfterThirtySeconds() async {
        await run(30)
        #expect(notifier.shown.isEmpty)
        await run(2)
        let expected = AlertNotification(
            target: AlertTarget(featureID: "level", itemID: "level"), title: "Level at 95%",
            body: "Above your 90% limit for 30 seconds.")
        #expect(notifier.shown == [expected])
        await run(2 * 60 * 60)
        #expect(notifier.shown.count == 1)
    }

    @Test func aShortSpikeSendsNothing() async {
        await run(20, at: 0.95)
        await run(2, at: 0.5)
        await run(20, at: 0.95)
        #expect(notifier.shown.isEmpty)
    }

    /// 88% after 92% is still past a 90% limit, as in the menu bar, so the time runs on. The alert
    /// waits for a value that is past it, or its text would be wrong.
    @Test func aValueHoveringAroundTheLimitCounts() async {
        for _ in 0..<5 {
            await run(2, at: 0.92)
            await run(4, at: 0.88)
        }
        await run(10, at: 0.88)
        #expect(notifier.shown.isEmpty)
        await run(2, at: 0.91)
        #expect(notifier.shown.map(\.title) == ["Level at 91%"])
    }

    @Test func aValueInsideTheMarginAllAlongSendsNothing() async {
        await run(2, at: 0.5)
        await run(120, at: 0.88)
        #expect(notifier.shown.isEmpty)
    }

    @Test func repeatsOnlyAfterAReturnAndThirtyMinutes() async {
        await harness.sendFirst()
        await run(10, at: 0.5)
        await run(20 * 60, at: 0.95)
        #expect(notifier.shown.count == 1)
        await run(10 * 60, at: 0.95)
        #expect(notifier.shown.count == 2)
    }

    // MARK: - Gaps

    @Test func timeAsleepDoesNotCount() async {
        await run(20)
        clock.sleep(.seconds(8 * 60 * 60))
        await run(30)
        #expect(notifier.shown.isEmpty)
        await run(4)
        #expect(notifier.shown.count == 1)
    }

    /// The first rate after sleep or a pause may be averaged over it, so a low one is no return
    /// to normal and a high one starts nothing.
    @Test func theFirstReadingAfterSleepIsLeftOut() async {
        await harness.sendFirst()
        clock.sleep(.seconds(60 * 60))
        await run(2, at: 0.1)
        await run(10 * 60, at: 0.95)
        #expect(notifier.shown.count == 1)

        await run(2, at: 0.5)
        clock.sleep(.seconds(60 * 60))
        await run(2, at: 0.95)
        await run(120, at: 0.88)
        #expect(!controller.warnings.isPast(0.9, itemID: "level"))
    }

    @Test func theFirstReadingAfterAPauseIsLeftOut() async {
        await harness.sendFirst()
        clock.wait(.seconds(60 * 60))
        controller.pause.toggle()
        controller.pause.toggle()
        await run(2, at: 0.1)
        await run(10 * 60, at: 0.95)
        #expect(notifier.shown.count == 1)
    }

    @Test func aPauseRestartsTheTime() async {
        await run(28)
        controller.pause.toggle()
        clock.wait(.seconds(60))
        controller.pause.toggle()
        await run(32)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.count == 1)
    }

    @Test func aMissingReadingNeitherStartsNorCompletesAnAlert() async {
        feature.level.value = nil
        await run(120)
        #expect(notifier.shown.isEmpty)
        await run(28, at: 0.95)
        feature.level.value = nil
        await run(2)
        await run(30, at: 0.95)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.count == 1)
        // Nor is it a return to normal.
        feature.level.value = nil
        await run(60 * 60)
        await run(10 * 60, at: 0.95)
        #expect(notifier.shown.count == 1)
    }

    // MARK: - Opening Gauge again

    /// A disk that stays full is reported once, not after every login.
    @Test func isNotSentAgainAfterALoginWhileStillPast() async {
        await harness.sendFirst()
        for _ in 0..<3 {
            clock.restart(offFor: .seconds(12 * 60 * 60))
            harness.relaunch()
            await run(60 * 60, at: 0.95)
        }
        #expect(notifier.shown.count == 1)
    }

    @Test func isSentAgainAfterAReturnSeenByTheNextLaunch() async {
        await harness.sendFirst()
        clock.restart(offFor: .seconds(12 * 60 * 60))
        harness.relaunch()
        await run(10, at: 0.5)
        await run(32, at: 0.95)
        #expect(notifier.shown.count == 2)
    }

    @Test func aReturnBeforeQuittingIsRemembered() async {
        await harness.sendFirst()
        await run(2, at: 0.5)
        clock.wait(.seconds(10 * 60))
        harness.relaunch()
        await run(15 * 60, at: 0.95)
        #expect(notifier.shown.count == 1)
        await run(6 * 60, at: 0.95)
        #expect(notifier.shown.count == 2)
    }

    /// macOS didn't take it, so the next launch owes it still.
    @Test func aRefusedAlertIsNotRemembered() async {
        notifier.status = .refused
        await run(32)
        #expect(notifier.refusedCount == 1)
        notifier.status = .allowed
        harness.relaunch()
        await run(32)
        #expect(notifier.shown.count == 1)
    }

    /// Turning it off and on asks to be told again.
    @Test func turningItOffIsRemembered() async {
        await harness.sendFirst()
        settings.setAlertEnabled(false, itemID: LevelFeature.itemID)
        await run(2)
        clock.restart(offFor: .seconds(60 * 60))
        settings.setAlertEnabled(true, itemID: LevelFeature.itemID)
        harness.relaunch()
        await run(32)
        #expect(notifier.shown.count == 2)
    }

    // MARK: - Permission and lifecycle

    /// Refused, an alert doesn't count as sent: it comes once the user allows it, if the value
    /// is still past the limit.
    @Test func aRefusedAlertIsSentOnceAllowed() async {
        notifier.status = .refused
        await run(32)
        #expect(notifier.refusedCount == 1 && notifier.shown.isEmpty)
        notifier.status = .allowed
        await run(30)
        #expect(notifier.shown.isEmpty)
        await run(2)
        #expect(notifier.shown.count == 1)
    }

    /// Only the switch in Settings asks.
    @Test func launchingAndSendingNeverAskForThePermission() async {
        notifier.status = .notAsked
        let sampler = Sampler(interval: .seconds(60))
        harness.center.start(sampler: sampler) { _ in }
        #expect(notifier.startCount == 1)
        await run(60)
        #expect(notifier.requestCount == 0)
        harness.center.stop()
    }

    /// On the sampler, it looks after each tick, and not at all while monitoring is paused.
    @Test func looksAfterEachTickUntilPaused() async {
        let sampler = Sampler(interval: .milliseconds(5))
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        let center = AlertCenter(controller: controller, notifier: notifier) { [clock] in
            clock.wait(.seconds(2))
            return clock.now
        }
        controller.reload()
        center.start(sampler: sampler) { _ in }
        sampler.start()
        #expect(await settles { notifier.shown.count == 1 })
        controller.pause.toggle()
        #expect(!sampler.isRunning)
        try? await Task.sleep(for: .milliseconds(30))
        let time = clock.now
        try? await Task.sleep(for: .milliseconds(60))
        #expect(clock.now == time)
        center.stop()
    }
}
