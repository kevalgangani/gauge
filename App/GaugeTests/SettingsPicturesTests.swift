import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Takes pictures of the app's own Settings window with this Mac's readings, for a visual check:
/// settings-<page>-<tab>-{light,dark}.png in GAUGE_RENDER_DIR. Does nothing without it.
///
/// `xcodebuild test` passes the folder on when it is given as TEST_RUNNER_GAUGE_RENDER_DIR.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] != nil))
struct SettingsPicturesTests {
    /// The test host is the app itself; SwiftUI keeps its delegate behind one of its own.
    private var app: AppDelegate? {
        NSApp.delegate.flatMap { Mirror(reflecting: $0).children.first { $0.label == "appDelegate" }?.value }
            as? AppDelegate
    }

    @Test func everyModulePage() async throws {
        let app = try #require(app)
        let restore = try settingsRestorer()
        defer { restore() }
        let model = app.settingsModel
        let cpu = try #require(model.modules.first { $0.id == "cpu" })
        model.addItem(try #require(model.entry(id: "cpu.load")).item, in: cpu)

        // The graphs need a few readings.
        try await Task.sleep(for: .seconds(15))
        for isDark in [false, true] {
            // Set before the window opens: glass that is there already keeps some of its old look.
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let window = try await openSettings(app)
            defer { window.close() }
            for module in model.sidebarModules {
                for tab in model.tabs(of: module) {
                    model.destination = .module(module.id, tab)
                    // A preview's process list needs two readings of its own.
                    if tab == .dropdown { try await Task.sleep(for: .seconds(5)) }
                    try await WindowRenderer.write(
                        window, named: "settings-\(module.id.rawValue)-\(tab.rawValue)", isDark: isDark)
                }
            }
            model.destination = .general
            try await WindowRenderer.write(window, named: "settings-general", isDark: isDark)
            model.destination = .combined
            try await WindowRenderer.write(window, named: "settings-combined", isDark: isDark)
        }
    }

    /// The popover of a colour, in CPU's Dropdown tab and in the options of its item:
    /// settings-colour-popover{,-item}-*.png.
    @Test func colourPopovers() async throws {
        let app = try #require(app)
        let restore = try settingsRestorer()
        defer { restore() }
        let model = app.settingsModel
        let orange = RGBAColor(red: 1, green: 0.58, blue: 0)
        model.setAppearance(MenuBarAppearance(color: orange), instanceID: "cpu")
        for isDark in [false, true] {
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let window = try await openSettings(app)
            defer { window.close() }
            for (tab, suffix) in [(SettingsTab.dropdown, ""), (.menuBar, "-item")] {
                model.destination = .module("cpu", tab)
                try await writeColourPopover(over: window, named: "settings-colour-popover\(suffix)", isDark: isDark)
            }
        }
    }

    private func writeColourPopover(over window: NSWindow, named name: String, isDark: Bool) async throws {
        // Lets the page fill, and makes the window look active.
        try await WindowRenderer.write(window, named: "settings-colours", isDark: isDark)
        // On a screen, behind the other windows: off the screens, the popover finds no place below
        // the well.
        let screen = try #require(NSScreen.screens.first).visibleFrame
        window.setFrameOrigin(CGPoint(x: screen.midX - 450, y: screen.midY - 200))
        let desktop = desktop(behind: window)
        defer { desktop.close() }
        window.orderBack(nil)
        desktop.orderBack(nil)
        let before = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
        try #require(window.contentView?.firstColorWell).performClick(nil)
        try await Task.sleep(for: .seconds(1.5))
        let popover = try #require(NSApp.windows.first { $0.isVisible && !before.contains($0.windowNumber) })
        try WindowRenderer.save(WindowRenderer.image(of: [popover, window, desktop]), named: name, isDark: isDark)
        popover.close()
        try await Task.sleep(for: .seconds(0.5))
    }

    /// Puts the test host's settings back to what they are now.
    private func settingsRestorer() throws -> () -> Void {
        let domain = try #require(Bundle.main.bundleIdentifier)
        let saved = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        return { UserDefaults.standard.setPersistentDomain(saved, forName: domain) }
    }

    /// Something for the popover's edge to let through, where it reaches past the window.
    private func desktop(behind window: NSWindow) -> NSWindow {
        let desktop = NSWindow(
            contentRect: window.frame.insetBy(dx: -130, dy: -240), styleMask: [.borderless], backing: .buffered,
            defer: false)
        desktop.isReleasedWhenClosed = false
        desktop.backgroundColor = NSColor(srgbRed: 0.36, green: 0.4, blue: 0.43, alpha: 1)
        return desktop
    }

    private func openSettings(_ app: AppDelegate) async throws -> NSWindow {
        _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        try await Task.sleep(for: .seconds(1))
        return try #require(
            NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" })
    }
}
