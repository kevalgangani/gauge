import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Takes pictures of General, the shortcuts sheet, About and Welcome in every state, for a visual
/// check: <page>-<state>-{light,dark}.png in GAUGE_RENDER_DIR. Does nothing without it.
///
/// The Settings window's own view with the app's modules, but with made-up shortcuts, updates and
/// login item: a debug build has none of these.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] != nil))
final class AppPagePicturesTests {
    private let app: AppDelegate
    private let updater = FakeUpdater()
    private let loginItem = FakeLoginItem()
    private let shortcuts = MemoryHotkeyStore()
    private let saved: [String: Any]
    private let domain: String

    init() throws {
        app = try #require(HostApp.delegate)
        domain = try #require(Bundle.main.bundleIdentifier)
        saved = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        updater.canCheckForUpdates = true
        updater.automaticallyChecksForUpdates = true
        updater.lastUpdateCheckDate = Date()
        for (name, code) in [
            ("dropdown.cpu", 8), ("dropdown.network", 45), ("dropdown.combined", 5), ("sound.nextOutput", 31),
            ("sound.micMute", 46), ("keepAwake.toggle", 40),
        ] {
            shortcuts.setHotkey(Hotkey(carbonKeyCode: code, carbonModifiers: 6144), named: name)
        }
    }

    isolated deinit {
        UserDefaults.standard.setPersistentDomain(saved, forName: domain)
        app.settingsModel.refreshEntries()
    }

    private var model: SettingsModel { app.settingsModel }

    private lazy var hotkeys: DropdownHotkeys = {
        let features = model.features
        return DropdownHotkeys(
            featureIDs: features.map { $0.featureID }, shortcuts: features.flatMap { $0.shortcuts }, store: shortcuts,
            setActions: { _ in })
    }()

    private func environment(_ view: some View, isConfigured: Bool = true) -> some View {
        view.environment(hotkeys)
            .environment(UpdatesModel(updater: updater, isConfigured: isConfigured, appVersion: "1.7.0"))
            .environment(app.welcome)
            .environment(app.alertPermission)
    }

    /// The Settings window at `page`, in both appearances. `before` runs once it is open.
    private func write(
        _ page: SettingsDestination, named name: String, isConfigured: Bool = true, height: CGFloat = 640,
        then before: (NSWindow) async throws -> Void = { _ in }
    ) async throws {
        for isDark in [false, true] {
            // Set before the window opens: glass that is there already keeps some of its old look.
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            model.destination = page
            let content = NSHostingController(
                rootView: environment(
                    SettingsView(model: model, appSwitcher: app.appSwitcher), isConfigured: isConfigured))
            content.sceneBridgingOptions = [.toolbars, .title]
            // On no screen from the start: the view brings its window to the front by itself.
            let window = NSWindow(
                contentRect: NSRect(x: -6000, y: 200, width: 900, height: height),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered,
                defer: false)
            window.alphaValue = 0
            window.contentViewController = content
            // The content gives the window its own height.
            window.setContentSize(NSSize(width: 900, height: height))
            window.setFrameOrigin(CGPoint(x: -6000, y: 200))
            window.alphaValue = 1
            // The app's own scene takes it from the page.
            window.title = page == .about ? "About" : "General"
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 900, height: height))
            defer { window.close() }
            try await before(window)
            try await WindowRenderer.write(window, named: name, isDark: isDark)
        }
    }

    // MARK: - General

    @Test func general() async throws {
        // Windows look active only from the first picture on.
        try await WindowRenderer.write(Color.clear.frame(height: 10), named: "first", width: 10)
        try await write(.general, named: "general")
        try await write(.general, named: "general-whole", height: 1000)
        model.addSpacer()
        model.combined.setEnabled(true)
        model.setModuleEnabled(false, "memory")
        model.keepsHistory = false
        model.togglePause()
        try await write(.general, named: "general-paused-history-off", height: 1080)
        model.togglePause()
        model.keepsHistory = true
    }

    @Test func launchAtLogin() async throws {
        loginItem.isEnabled = true
        loginItem.needsApproval = true
        let rows = Form { Section { LaunchAtLoginRows(loginItem: loginItem) } }.formStyle(.grouped)
        try await WindowRenderer.write(rows.frame(height: 150), named: "general-login-approval", width: 686)
    }

    // MARK: - Shortcuts

    @Test func shortcutsSheet() async throws {
        try await WindowRenderer.write(environment(ShortcutsSheet(model: model)), named: "shortcuts", width: 480)
    }

    // MARK: - About

    @Test func about() async throws {
        let states: [(String, UpdateState)] = [
            ("up-to-date", .upToDate), ("opened", .unknown), ("checking", .checking),
            ("available", .available(version: "2.0.0")), ("downloading", .downloading(version: "2.0.0")),
            ("ready", .readyToInstall(version: "2.0.0")),
            ("check-failed", .checkFailed(reason: "The Internet connection appears to be offline.")),
            ("update-failed", .updateFailed(reason: "The update is improperly signed and could not be validated.")),
        ]
        for (name, state) in states {
            updater.state = state
            updater.canCheckForUpdates = state != .checking
            try await write(.about, named: "about-\(name)")
        }
        try await write(.about, named: "about-not-set-up", isConfigured: false)
    }

    // MARK: - Other languages

    /// The pages in less room by as much as texts are longer in some languages, and from right to left.
    @Test func otherLanguages() async throws {
        updater.state = .checkFailed(reason: "The Internet connection appears to be offline.")
        model.addSpacer()
        for (name, direction) in [("long", LayoutDirection.leftToRight), ("rtl", .rightToLeft)] {
            let factor = name == "long" ? 1.4 : 1
            let page = (686 / factor).rounded()
            let sheet = (480 / factor).rounded()
            let window = (640 / factor).rounded()
            let welcome = WelcomeModel(
                settingsModel: model, settings: SettingsStore(defaults: TestDefaults().defaults), loginItem: loginItem)
            try await write(
                GeneralSettingsPane(model: model, loginItem: loginItem).frame(height: 1000), direction,
                named: "general-\(name)", width: page)
            try await write(AboutPane().frame(height: 600), direction, named: "about-\(name)", width: page)
            try await write(
                ShortcutsSheet(model: model, width: sheet), direction, named: "shortcuts-\(name)", width: sheet)
            try await write(
                WelcomeView(model: welcome, width: window) {}, direction, named: "welcome-\(name)", width: window)
        }
    }

    private func write(
        _ view: some View, _ direction: LayoutDirection, named name: String, width: CGFloat
    ) async throws {
        try await WindowRenderer.write(
            environment(view).environment(\.layoutDirection, direction), named: name, width: width)
    }

    // MARK: - Welcome

    @Test func welcome() async throws {
        // Not the debug app's own: it must not show Welcome the next time.
        let firstLaunch = SettingsStore(defaults: TestDefaults().defaults)
        for isDark in [false, true] {
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            for name in ["first", "all", "none", "missing"] {
                let welcome = WelcomeModel(
                    settingsModel: model, settings: firstLaunch, loginItem: loginItem,
                    unavailableItemIDs: name == "missing" ? ["temperature", "fans", "cpu.gpu", "battery"] : [])
                if name == "all" || name == "none" {
                    for row in welcome.rows { welcome.setOn(name == "all", row) }
                }
                let controller = WelcomeWindowController { welcome }
                let window = controller.makeWindow()
                // The graphs need a few readings.
                try await Task.sleep(for: .seconds(6))
                try await WindowRenderer.write(window, named: "welcome-\(name)", isDark: isDark)
                window.close()
            }
        }
    }
}
