import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins the drawn Welcome window: its cards, Continue, the red button and what ends with it.
@MainActor
@Suite(.showsNothing, .serialized)
final class WelcomeWindowTests: WelcomeTestCase {
    private var shown: [NSWindow] = []

    /// The window's controller, which shows the window on no screen.
    private func open(_ features: [any Feature] = everyModule) throws -> (WelcomeWindowController, NSWindow) {
        let controller = WelcomeWindowController(
            makeModel: { [unowned self] in makeModel(features) },
            bringToFront: { [unowned self] window in
                window.setFrameOrigin(CGPoint(x: -6000, y: 200))
                // macOS can move it back onto a screen.
                window.alphaValue = 0
                window.orderFrontRegardless()
                shown.append(window)
            })
        controller.show()
        return (controller, try #require(shown.last))
    }

    private func element(_ label: String, in window: NSWindow) async throws -> AccessibilityElement {
        var found: AccessibilityElement?
        #expect(
            await waitUntil {
                found = window.contentView.flatMap { view in
                    AccessibilityElement(of: view).all.first { $0.label.hasPrefix(label) }
                }
                return found != nil
            }, "\(label)")
        return try #require(found)
    }

    @Test func aCardsSwitchChoosesItsModuleAndContinueSavesIt() async throws {
        let disk = WelcomeFeature<DiskID>(["disk": false])
        let (controller, window) = try open(modules(with: disk))
        defer { window.close() }
        let card = try await element("disk", in: window)
        #expect(card.role == NSAccessibility.Role.checkBox.rawValue)
        #expect(card.label.contains("Space and activity"))
        card.press { disk.isRunning }
        #expect(!settings.isEnabled(itemID: "disk", default: false))
        try await element("Continue", in: window).press { !controller.isShowing }
        #expect(!controller.isShowing)
        #expect(settings.isEnabled(itemID: "disk", default: false))
        #expect(settings.hasSeenWelcome)
        #expect(loginItem.isEnabled)
    }

    /// The red button is Continue, and nothing goes on for a window that is gone.
    @Test func theRedButtonSavesAndEndsWhatTheWindowStarted() throws {
        let bluetooth = WelcomeFeature<BluetoothID>([:])
        let (controller, window) = try open(modules(with: bluetooth))
        #expect(bluetooth.openDetails == 1)
        window.performClose(nil)
        #expect(!controller.isShowing)
        #expect(settings.hasSeenWelcome)
        #expect(self.controller?.displayedItemIDs == ["cpu", "memory", "temperature"])
        #expect(bluetooth.openDetails == 0)
        #expect(self.controller?.heldModules.isEmpty == true)
    }

    @Test func aRefusedLoginItemKeepsTheWindowAndSaysWhy() async throws {
        loginItem.error = FakeLoginItem.Failure()
        let (controller, window) = try open()
        defer { window.close() }
        try await element("Continue", in: window).press { !self.loginItem.changes.isEmpty }
        #expect(controller.isShowing)
        #expect(!settings.hasSeenWelcome)
        let view = try #require(window.contentView)
        #expect(
            await waitUntil {
                AccessibilityElement(of: view).all.contains { $0.spoken.contains("Registration failed.") }
            }
        )
    }

    @Test func aGreyCardCannotBeTurnedOn() async throws {
        let (_, window) = try open(modules(with: WelcomeFeature<SensorsID>([:], isAvailable: false)))
        defer { window.close() }
        let card = try await element("sensors", in: window)
        #expect(!card.isEnabled)
        #expect(card.label.contains("Not available on this Mac"))
    }
}
