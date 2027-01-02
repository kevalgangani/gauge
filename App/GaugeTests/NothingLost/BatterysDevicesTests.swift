import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Battery says how many Bluetooth devices are connected for somebody who never chose one, as 1.7.0 did:
/// wherever its dropdown is shown, and only as long.
///
/// With the app's real modules and what starts them. A line about a module that nobody starts, or that
/// reads nothing once it is started, isn't there, and nothing else says so.
@MainActor
@Suite(.showsNothing, .serialized)
struct BatterysDevicesTests {
    private static let line = "Bluetooth, 1 device"
    private let modules = StandInModules(saved: ["hasSeenWelcome": true])

    private var controller: StatusBarController { modules.controller }

    /// Whether what `popover` shows has the line.
    private func hasLine(_ popover: DropdownPopoverController, _ line: String = line) -> Bool {
        AccessibilityElement(of: popover.content.view).all.contains { $0.isButton && $0.spoken == line }
    }

    /// Nothing is read before anybody looks, nor afterwards, and no old count is left.
    private func isAtRest() -> Bool {
        !controller.startedFeatures.contains("bluetooth")
            && controller.relatedSummary(of: "bluetooth")?.value?.isEmpty != false
    }

    @Test func itsDropdownSaysSo() async throws {
        controller.reload()
        await controller.waitForItems()
        #expect(isAtRest())
        let dropdown = try #require(controller.entries["battery"]?.popoverContent)
        var reloads = 0
        controller.onShownModulesChange = { _, _ in reloads += 1 }
        var changes = 0
        controller.onItemsChange = { changes += 1 }
        for _ in 0..<2 {
            controller.toggleDropdown(itemID: "battery")
            #expect(await waitUntil { hasLine(dropdown) })
            controller.closeAllDropdowns(nil)
            #expect(await waitUntil { !controller.isAnyDropdownOpen && isAtRest() })
            // It keeps its place, so that nothing moves the next time.
            #expect(await waitUntil { hasLine(dropdown, "Bluetooth, Loading") })
        }
        // Settings hears of the mouse. The menu bar has nothing of it.
        #expect(changes > 0 && reloads == 0)
    }

    @Test func soDoesTheOneInCombined() async throws {
        modules.model.combined.setEnabled(true)
        modules.settings.combinedDropdownModules = ["cpu", "battery"]
        controller.reload()
        await controller.waitForItems()
        let combined = try #require(controller.combined)
        let battery = try #require(controller.moduleOn("battery"))
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { !combined.lifecycle.summarized.isEmpty })
        #expect(isAtRest())
        controller.showModuleInCombined(battery)
        #expect(await waitUntil { hasLine(combined.popoverContent) })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen && isAtRest() })
    }

    /// The preview is a picture, which VoiceOver skips, so the line is asked for as the preview does.
    @Test func soDoesThePreviewInSettings() async throws {
        let battery = try #require(modules.model.modules.first { $0.id == "battery" })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 600), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        defer { window.close() }
        #expect(isAtRest())
        window.contentView = NSHostingView(
            rootView: DropdownPreview(model: modules.model, module: battery, canBeSeen: \.isVisible))
        window.orderFrontRegardless()
        #expect(
            await waitUntil(each: window.layOut) { controller.relatedSummary(of: "bluetooth")?.value == "1 device" })
        window.close()
        #expect(await waitUntil(each: window.layOut) { isAtRest() })
    }
}
