import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins that nobody sees what the app's tests open: it is transparent when it comes on screen, not only afterwards.
@MainActor
@Suite(.showsNothing, .serialized)
struct UnseenWindowsTests {
    @Test func aWindowShownAsTheAppDoesIsTransparent() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let sight = FirstSight()
        sight.watch(window)
        DockPresence.activateAndOrderFront(window)
        #expect(sight.alphas == [0])
    }

    @Test func settingsAreTransparent() async throws {
        let sight = FirstSight()
        let window = try await HostApp.openSettings()
        #expect(window.alphaValue == 0)
        window.close()
        sight.watch(window)
        _ = try await HostApp.openSettings()
        defer { window.close() }
        // SwiftUI takes it away and brings it back once more.
        #expect(Set(sight.alphas) == [0])
    }

    /// An item's own dropdown, twice, and the Combined one.
    @Test func dropdownsAreTransparent() async {
        let settings = SettingsStore(defaults: TestDefaults().defaults)
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = StatusBarController(
            features: [MainFeature(itemIDs: ["main"])], settings: settings, sampler: Sampler(),
            activator: QuietActivator())
        controller.reload()
        await controller.waitForItems()
        let sight = FirstSight()
        sight.watchPopovers()
        for count in 1...2 {
            controller.toggleDropdown(itemID: "main")
            #expect(await waitUntil { sight.alphas.count == count })
            controller.closeAllDropdowns(nil)
            #expect(await waitUntil { !controller.isAnyDropdownOpen })
        }
        #expect(controller.toggleCombinedDropdown())
        #expect(await waitUntil { sight.alphas.count == 3 })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
        #expect(sight.alphas == [0, 0, 0])
    }

    @Test func aPagesPopoverIsTransparent() async throws {
        let page = HostedView(PopoverPage())
        page.window.alphaValue = 0
        defer { page.window.close() }
        let sight = FirstSight()
        sight.watchPopovers()
        let button = try #require(try await page.elements().first { $0.label == "Open" })
        let popover = try await OpenedPopover.window(over: page.window) { button.press() }
        defer { popover.close() }
        #expect(sight.alphas == [0])
    }
}

private struct PopoverPage: View {
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Text(verbatim: "Open")
        }
        .popover(isPresented: $isOpen) { Text(verbatim: "Opened").padding() }
    }
}

/// How opaque windows are at the moment they come on screen, each time.
@MainActor
private final class FirstSight: NSObject {
    private(set) var alphas: [CGFloat] = []
    /// By window: a popover can come back in the one it had.
    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var visible: Set<ObjectIdentifier> = []

    func watch(_ window: NSWindow) {
        observations[ObjectIdentifier(window)] = window.observe(\.isVisible) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.look(at: window) }
        }
    }

    /// macOS can tell more than once that a window is there.
    private func look(at window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard window.isVisible else {
            visible.remove(id)
            return
        }
        if visible.insert(id).inserted { alphas.append(window.alphaValue) }
    }

    /// Watches the window of each popover that opens from now on.
    func watchPopovers() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(willShow), name: NSPopover.willShowNotification, object: nil)
    }

    @objc private func willShow(_ notification: Notification) {
        let popover = notification.object as? NSPopover
        if let window = popover?.contentViewController?.view.window { watch(window) }
    }
}
