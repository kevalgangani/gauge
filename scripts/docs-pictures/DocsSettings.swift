import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import HotkeyKit
import SwiftUI
import Testing

@testable import ClipboardFeature
@testable import CopyTextFeature
@testable import Gauge
@testable import SwitcherFeature

/// The Settings pages in the README and on the website: the app's own window, with the modules on a made-up
/// Mac and settings in memory. See scripts/draw-docs-pictures.py.
@Suite(.serialized) @MainActor struct DocsSettings {
    private struct Page {
        let destination: SettingsDestination
        let title: String
        let name: String
        /// The tab to turn to, for the App Switcher, whose tabs aren't part of the destination.
        var tab: String?
    }

    private static let pages = [
        Page(destination: .general, title: "General", name: "settings-general"),
        Page(destination: .module("cpu", .menuBar), title: "CPU", name: "settings-menu-bar"),
        Page(destination: .module("cpu", .dropdown), title: "CPU", name: "settings-dropdown"),
        Page(destination: .appSwitcher, title: "App Switcher", name: "settings-app-switcher", tab: "Appearance"),
    ]
    private static let size = NSSize(width: 900, height: 700)

    @Test func pages() async throws {
        await runApp()
        // The preview takes readings of its own when it opens, so there are more than the graphs have.
        let modules = await MadeUpModules(.fine, samples: 300, spare: 60)
        modules.settings.registerModuleDefault(false, "clock")
        let sampler = Sampler(interval: .seconds(2))
        let controller = StatusBarController(
            features: modules.all, settings: modules.settings, sampler: sampler, activator: QuietActivator(),
            isWaitingForWelcome: true)
        let copyText = self.copyText()
        let clipboard = self.clipboard()
        controller.tools = [copyText, clipboard]
        let model = SettingsModel(
            features: modules.all, settings: modules.settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: true) { nil })
        let cpu = try #require(model.modules.first { $0.id == "cpu" })
        model.addItem(try #require(model.entry(id: "cpu.load")).item, in: cpu)
        let shortcuts = MemoryHotkeyStore()
        shortcuts.setHotkey(Hotkey(carbonKeyCode: 8, carbonModifiers: 6144), named: "dropdown.cpu")
        let hotkeys = DropdownHotkeys(
            featureIDs: modules.all.map { $0.featureID }, shortcuts: modules.all.flatMap { $0.shortcuts },
            store: shortcuts, setActions: { _ in })
        let view = SettingsView(model: model, appSwitcher: appSwitcher(), copyText: copyText, clipboard: clipboard)
            .environment(hotkeys).environment(\.warningStates, controller.warnings)
            .environment(UpdatesModel(updater: FakeUpdater(), isConfigured: true, appVersion: ""))
            .environment(AlertPermission(provider: SilentAlertNotifier()))
            .environment(
                WelcomeWindowController {
                    WelcomeModel(settingsModel: model, settings: modules.settings, loginItem: FakeLoginItem())
                })

        // Windows look active only from the first picture of all on.
        try await WindowRenderer.write(Color.clear.frame(height: 10), named: "not-used", width: 10)
        for page in Self.pages {
            for isDark in [false, true] {
                // Set before the window opens: glass that is there already keeps some of its old look.
                NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                defer { NSApp.appearance = nil }
                model.destination = page.destination
                let window = window(for: view, title: page.title)
                defer { window.close() }
                // Orders it in. The graphs need a moment then.
                try await WindowRenderer.write(window, named: "not-used", isDark: isDark)
                if let tab = page.tab {
                    try #require(AccessibilityElement(of: window).all.first { $0.label == tab && $0.canBePressed })
                        .press()
                }
                try await Task.sleep(for: .seconds(3))
                try ViewRenderer.save(
                    PictureFrame.framed(window, corners: nil, isDark: isDark),
                    named: page.name, isDark: isDark)
            }
        }
    }

    /// Has this process take events as an app does: only then does macOS put the mark of the open tab in its place.
    /// It can't come to the front and has no icon in the Dock.
    private func runApp() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        await withCheckedContinuation { (running: CheckedContinuation<Void, Never>) in
            // From a timer the main queue is served meanwhile, and with it this test.
            let timer = Timer(timeInterval: 0.01, repeats: false) { _ in
                RunLoop.main.perform { running.resume() }
                MainActor.assumeIsolated { NSApplication.shared.run() }
            }
            RunLoop.main.add(timer, forMode: .default)
        }
    }

    /// Switched on, with everything allowed. It never starts.
    private func appSwitcher() -> AppSwitcher {
        let defaults = TestDefaults(["switcher.enabled": true]).defaults
        let keys = StandInKeys(MacChanges())
        return AppSwitcher(
            engine: SwitcherEngine(
                settings: SwitcherSettings(defaults: defaults),
                keeper: SystemShortcutKeeper(shortcuts: keys, defaults: defaults), keys: keys,
                readConditions: { Conditions() }))
    }

    /// Off, as it is until someone turns it on.
    private func copyText() -> CopyText {
        CopyText(
            settings: CopyTextSettings(defaults: TestDefaults([:]).defaults),
            mac: CopyText.Mac(show: { _ in }, hide: {}))
    }

    /// Off as well.
    private func clipboard() -> Clipboard {
        Clipboard(settings: ClipboardSettings(defaults: TestDefaults([:]).defaults), readText: { _ in nil })
    }

    /// The Settings window, on no screen.
    private func window(for view: some View, title: String) -> NSWindow {
        let content = NSHostingController(rootView: view)
        content.sceneBridgingOptions = [.toolbars, .title]
        let window = ActiveApp.Window(
            contentRect: NSRect(origin: CGPoint(x: -6000, y: 200), size: Self.size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        // Transparent until `WindowRenderer` has checked that it is off every screen.
        window.alphaValue = 0
        window.contentViewController = content
        window.setContentSize(Self.size)
        window.setFrameOrigin(CGPoint(x: -6000, y: 200))
        window.title = title
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(Self.size)
        return window
    }
}
