import AppKit
import GaugeUI
import Testing

@testable import Gauge

/// Pins when Gauge is a normal app, with a Dock icon: while Settings or the history window is open.
@MainActor
@Suite struct DockPresenceTests {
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
        }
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

/// What a ``DockPresence`` asks for.
@MainActor
private final class PolicyRecord {
    private(set) var policy: NSApplication.ActivationPolicy?
    /// The policy at the moment the last window came to the front.
    private(set) var policyWhenShown: NSApplication.ActivationPolicy?
    private(set) lazy var presence = DockPresence { [weak self] in
        self?.policy = $0
    } bringToFront: { [weak self] window in
        self?.policyWhenShown = self?.policy
        window.orderFront(nil)
    }
}
