import AppKit
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Pins when Gauge is a normal app, with a Dock icon: while Settings or the history window is open.
@MainActor
@Suite(.showsNothing) struct DockPresenceTests {
    /// A window that counts as open without being seen.
    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        return window
    }

    @Test func gaugeIsANormalAppUntilTheLastWindowCloses() {
        let record = PolicyRecord()
        let presence = record.presence
        let settings = makeWindow()
        let history = makeWindow()
        presence.show(settings)
        presence.show(history)
        #expect(record.policy == .regular)
        settings.close()
        #expect(record.policy == .regular)
        history.close()
        #expect(record.policy == .accessory)
    }

    /// SwiftUI shows the same Settings window again.
    @Test func aWindowShownAgainCountsAgain() {
        let record = PolicyRecord()
        let presence = record.presence
        let window = makeWindow()
        for _ in 0..<2 {
            presence.prepareForWindow()
            presence.show(window)
            #expect(record.policy == .regular)
            window.close()
            #expect(record.policy == .accessory)
            record.wait(.seconds(1))
        }
    }

    /// The Dock forgets an icon that is given up twice within about half a second: it stays there for good,
    /// with no app behind it. So the second time waits until the Dock is done with the first.
    @Test func theIconIsNeverGivenUpTwiceAtOnce() {
        let record = PolicyRecord()
        let settings = makeWindow()
        record.presence.show(settings)
        record.wait(.seconds(60))
        settings.close()
        #expect(record.goodbyes == [.seconds(60)])
        for _ in 0..<3 {
            record.wait(.milliseconds(100))
            record.presence.show(settings)
            record.wait(.milliseconds(100))
            settings.close()
        }
        #expect(record.policy == .regular)
        record.wait(.seconds(5))
        #expect(record.goodbyes == [.seconds(60), .seconds(60) + DockPresence.dockTime])
        #expect(record.policy == .accessory)
    }

    /// Settings that is opened again while the icon is about to go keeps it.
    @Test func aWindowThatOpensMeanwhileKeepsTheIcon() {
        let record = PolicyRecord()
        let settings = makeWindow()
        for _ in 0..<2 {
            record.presence.show(settings)
            record.wait(.milliseconds(100))
            settings.close()
        }
        // Something else opens the window, which isn't there yet when the time is up.
        record.presence.prepareForWindow()
        record.wait(.seconds(2))
        #expect(record.policy == .regular)
        record.presence.show(settings)
        record.wait(.seconds(2))
        #expect(record.policy == .regular && record.goodbyes.count == 1)
        settings.close()
        #expect(record.policy == .accessory && record.goodbyes.count == 2)
    }

    /// The host of these tests is Gauge itself. Its windows open and close much faster than anybody can
    /// click, and once filled the Dock with icons. It never gets one, and never comes to the front.
    @Test func theHostOfTheTestsStaysOutOfTheDock() {
        #expect(TestHost.isRunning)
        let window = makeWindow()
        defer { window.close() }
        DockPresence.shared.prepareForWindow()
        #expect(NSApp.activationPolicy() != .regular)
        DockPresence.shared.show(window)
        #expect(NSApp.activationPolicy() != .regular && !NSApp.isActive)
        #expect(window.isVisible)
    }

    /// Before the window comes to the front: a dropdown that closes for it gives focus back to the
    /// app before it as long as Gauge has no Dock icon.
    @Test func theDockIconComesBeforeTheWindow() {
        let record = PolicyRecord()
        record.presence.show(makeWindow())
        #expect(record.policyWhenShown == .regular)
    }

    /// The history window follows the rule, which it once didn't: it opened behind other apps.
    @Test func theHistoryWindowGivesGaugeADockIcon() throws {
        let record = PolicyRecord()
        let controller = HistoryWindowController(presence: record.presence)
        let source = DropdownHistorySource(
            feature: MainFeature.id, charts: [], selection: HistoryRangeSelection(), load: { _, _ in .off },
            openWindow: {}, openSettings: {})
        controller.show(MainFeature(itemIDs: []), source: source)
        #expect(record.policy == .regular)
        try #require(controller.window).close()
        #expect(record.policy == .accessory)
    }
}

/// What a ``DockPresence`` asks for, at a time that stands still until it is moved on.
@MainActor
private final class PolicyRecord {
    private(set) var policy: NSApplication.ActivationPolicy?
    /// The policy at the moment the last window came to the front.
    private(set) var policyWhenShown: NSApplication.ActivationPolicy?
    /// When the icon was given up.
    private(set) var goodbyes: [Duration] = []
    private var time = Duration.zero
    private var waiting: [(at: Duration, action: @MainActor () -> Void)] = []

    private(set) lazy var presence = DockPresence(
        setPolicy: { [weak self] in
            guard let self else { return }
            if $0 == .accessory, policy == .regular { goodbyes.append(time) }
            policy = $0
        },
        bringToFront: { [weak self] window in
            self?.policyWhenShown = self?.policy
            // The history window is the app's own, and nobody is to see it.
            window.alphaValue = 0
            window.orderBack(nil)
        },
        time: DockPresence.Time(
            now: { [weak self] in self?.time ?? .zero },
            after: { [weak self] delay, action in
                guard let self else { return }
                waiting.append((time + delay, action))
            }))

    func wait(_ duration: Duration) {
        let end = time + duration
        while let next = waiting.filter({ $0.at <= end }).min(by: { $0.at < $1.at }) {
            waiting.removeAll { $0.at == next.at }
            time = max(time, next.at)
            next.action()
        }
        time = end
    }
}
