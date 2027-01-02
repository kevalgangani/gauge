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
    @Test func everyModulePage() async throws {
        let app = try #require(HostApp.delegate)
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
            let window = try await HostApp.openSettings()
            defer { closeUnseen(window) }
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
            model.destination = .appSwitcher
            try await WindowRenderer.write(window, named: "settings-appSwitcher", isDark: isDark)
        }
    }

    /// The popover of a colour, in CPU's Dropdown tab and in the options of its item:
    /// settings-colour-popover{,-item}-*.png.
    @Test func colourPopovers() async throws {
        let app = try #require(HostApp.delegate)
        let restore = try settingsRestorer()
        defer { restore() }
        let model = app.settingsModel
        let orange = RGBAColor(red: 1, green: 0.58, blue: 0)
        model.setAppearance(MenuBarAppearance(color: orange), instanceID: "cpu")
        for isDark in [false, true] {
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let window = try await HostApp.openSettings()
            defer { closeUnseen(window) }
            for (tab, suffix) in [(SettingsTab.dropdown, ""), (.menuBar, "-item")] {
                model.destination = .module("cpu", tab)
                try await writeColourPopover(over: window, named: "settings-colour-popover\(suffix)", isDark: isDark)
            }
        }
    }

    /// The Combined page with four readings, with the popover of one and with Add Reading:
    /// settings-combined-{page,style,add,off}-*.png.
    @Test func combinedPage() async throws {
        let app = try #require(HostApp.delegate)
        let restore = try settingsRestorer()
        defer { restore() }
        let model = app.settingsModel
        model.combined.setEnabled(true)
        for reading in model.combined.readings { model.combined.remove(reading) }
        for (id, style) in [
            ("cpu", MenuBarStyle.labelValue), ("memory", .ring), ("temperature", .value), ("network", .value),
        ] {
            guard let item = model.entry(id: id)?.item, let row = model.combined.add(item) else { continue }
            let reading = try #require(model.combined.readings.first { $0.id == row })
            if let choice = reading.choices.all.first(where: { $0.itemID == id && $0.style == style }) {
                model.combined.setChoice(choice, of: reading)
            }
        }
        try await Task.sleep(for: .seconds(6))
        for isDark in [false, true] {
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let window = try await HostApp.openSettings()
            defer { closeUnseen(window) }
            model.destination = .combined
            try await WindowRenderer.write(window, named: "settings-combined-page", isDark: isDark)
            // The labels as the app writes them in this language; the first reading's Options is CPU's.
            let options = String(localized: "\("\u{1}") Options").components(separatedBy: "\u{1}")
            let add = String(localized: "Add Reading")
            let buttons: [(matches: (String) -> Bool, name: String)] = [
                ({ $0.hasPrefix(options[0]) && $0.hasSuffix(options[options.count - 1]) }, "style"),
                ({ $0 == add }, "add"),
            ]
            for (matches, name) in buttons {
                try await writePopover(over: window, named: "settings-combined-\(name)", isDark: isDark) {
                    let root = AccessibilityElement(of: try #require(window.contentView))
                    try #require(root.all.first { matches($0.label) && $0.canBePressed }).press()
                }
            }
            model.combined.setEnabled(false)
            try await WindowRenderer.write(window, named: "settings-combined-off", isDark: isDark)
            model.combined.setEnabled(true)
        }
    }

    private func writeColourPopover(over window: NSWindow, named name: String, isDark: Bool) async throws {
        try await writePopover(over: window, named: name, isDark: isDark) {
            try #require(window.contentView?.firstColorWell).performClick(nil)
        }
    }

    /// A picture of `window` with the popover that `open` brings up over it.
    private func writePopover(
        over window: NSWindow, named name: String, isDark: Bool, open: () throws -> Void
    ) async throws {
        // Lets the page fill, and makes the window look active.
        try await WindowRenderer.write(window, named: "settings-behind-a-popover", isDark: isDark)
        // On a screen, behind the other windows: off the screens, the popover finds no place below
        // the well.
        let screen = try #require(NSScreen.screens.first).visibleFrame
        window.setFrameOrigin(CGPoint(x: screen.midX - 450, y: screen.midY - 200))
        let desktop = desktop(behind: window)
        defer { desktop.close() }
        window.orderBack(nil)
        desktop.orderBack(nil)
        let popover = try await OpenedPopover.window(over: window, open)
        popover.alphaValue = 1
        try await Task.sleep(for: .seconds(1.5))
        try ViewRenderer.save(WindowRenderer.image(of: [popover, window, desktop]), named: name, isDark: isDark)
        popover.close()
        try await Task.sleep(for: .seconds(0.5))
    }

    /// Closes the Settings window, which the other tests use as well, as transparent as they expect it.
    private func closeUnseen(_ window: NSWindow) {
        window.alphaValue = 0
        window.close()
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
}
