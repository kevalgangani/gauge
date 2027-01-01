import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import ClipboardFeature
@testable import Gauge

/// Takes pictures of General, Clipboard, the shortcuts sheet, About and Welcome in every state, for a visual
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
            featureIDs: features.map { $0.featureID },
            shortcuts: features.flatMap { $0.shortcuts } + model.toolShortcuts.map(\.shortcut), store: shortcuts,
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
        sidebarSize: SidebarRowSize? = nil, then before: (NSWindow) async throws -> Void = { _ in }
    ) async throws {
        for isDark in [false, true] {
            // Set before the window opens: glass that is there already keeps some of its old look.
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            model.destination = page
            let content = NSHostingController(
                rootView: environment(
                    SettingsView(
                        model: model, appSwitcher: app.appSwitcher, copyText: app.copyText, clipboard: app.clipboard
                    )
                    .transformEnvironment(\.sidebarRowSize) { $0 = sidebarSize ?? $0 },
                    isConfigured: isConfigured))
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
            window.title =
                switch page {
                case .about: String(localized: "About")
                case .clipboard: String(localized: "Clipboard")
                default: String(localized: "General")
                }
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 900, height: height))
            defer { window.close() }
            try await before(window)
            try await WindowRenderer.write(window, named: name, isDark: isDark)
        }
    }

    /// The sidebar at System Settings' large icon size, which also draws the names larger.
    @Test func theLargeSidebar() async throws {
        try await write(.general, named: "sidebar-large", sidebarSize: .large)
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

    // MARK: - Tools

    @Test func clipboard() async throws {
        defer { app.clipboard.isEnabled = false }
        try await write(.clipboard, named: "clipboard-off")
        app.clipboard.isEnabled = true
        DefaultToolHotkeys.setOnce(store: shortcuts, defaults: TestDefaults().defaults, names: hotkeys.names, inUse: [])
        try await write(.clipboard, named: "clipboard-on")
        try await write(.clipboard, named: "clipboard-on-whole", height: 1080)
    }

    /// The sheet about macOS's permission, which this Mac may never ask for, in each of its steps.
    @Test func clipboardAccess() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        var access = PasteboardAccess.notAsked
        // Nothing is ever copied, and the sheet stays as long as it takes.
        let mac = Mac(
            access: { access }, changeCount: { 0 }, read: { _, _ in .nothing }, readOneForm: { _, _ in false },
            source: { front, _ in front },
            frontApp: { ClipSource() }, openPasteboardSettings: {}, playSound: {},
            sleep: { _ in try? await Task.sleep(for: .seconds(60)) }, every: { _, _, _ in {} },
            write: { _, _ in nil }, frontPID: { nil }, hasAccessibility: { false }, hasSecureInput: { false },
            hasKeyWindow: { false }, modifiersAreDown: { false }, pressPaste: { false })
        let recorder = Recorder(
            mac: mac, settings: settings, store: ClipStore(directory: folder), helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        let setup = try #require(tool.access)
        try await WindowRenderer.write(Color.clear.frame(height: 10), named: "first", width: 10)
        try await WindowRenderer.write(tool.setup, named: "access-1-explaining", width: 440)
        setup.proceed()
        try await WindowRenderer.write(tool.setup, named: "access-1-waiting", width: 440)
        access = .asks
        await recorder.check()
        try await WindowRenderer.write(tool.setup, named: "access-2-allowing", width: 440)
        access = .allowed
        await recorder.check()
        try await WindowRenderer.write(tool.setup, named: "access-3-done", width: 440)
        try await clipboardCannotSave()
        await recorder.flush()
        await recorder.cleaning?.value
    }

    /// macOS allows it, but a file is where the history's folder would be.
    private func clipboardCannotSave() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data().write(to: file)
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        var access = PasteboardAccess.asks
        let mac = Mac(
            access: { access }, changeCount: { 0 }, read: { _, _ in .nothing }, readOneForm: { _, _ in false },
            source: { front, _ in front }, frontApp: { ClipSource() }, openPasteboardSettings: {}, playSound: {},
            sleep: { _ in }, every: { _, _, _ in {} },
            write: { _, _ in nil }, frontPID: { nil }, hasAccessibility: { false }, hasSecureInput: { false },
            hasKeyWindow: { false }, modifiersAreDown: { false }, pressPaste: { false })
        let store = ClipStore(directory: file.appending(path: "Clipboard"))
        let recorder = Recorder(
            mac: mac, settings: settings, store: store, helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        await recorder.cleaning?.value
        access = .allowed
        await recorder.check()
        #expect(tool.access?.step == .cannotSave)
        try await WindowRenderer.write(tool.setup, named: "access-4-cannot-save", width: 440)
        await recorder.flush()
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

    /// The sheet itself, whose bar with Done only a window has.
    @Test func openSourcePackages() async throws {
        for name in ["packages", "packages-licence"] {
            for isDark in [false, true] {
                let page = HostedView(environment(AboutPane()), width: 686, isDark: isDark)
                // The labels as the app writes them in the language these pictures are drawn in.
                let sheet = try await page.sheet(openedWith: String(localized: "Show Open-Source Packages"))
                if name == "packages-licence" {
                    let controls = AccessibilityElement(of: sheet).all
                    let licence = String(localized: "Show the licence of \("KeyboardShortcuts")")
                    try #require(controls.first { $0.label == licence }).press()
                }
                // The window server has no picture of a transparent window, so the sheet draws itself, with the
                // frame that the bar with Done has its background from.
                try await Task.sleep(for: .seconds(1))
                let frame = try #require(sheet.contentView?.superview)
                try ViewRenderer.save(ViewRenderer.image(of: frame), named: name, isDark: isDark)
                page.window.endSheet(sheet)
                page.window.close()
            }
        }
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
            let packages = Form {
                ForEach(OpenSourcePackage.all) { package in Section { OpenSourcePackageRows(package: package) } }
            }
            try await write(
                packages.formStyle(.grouped).frame(height: 480), direction, named: "packages-\(name)",
                width: (560 / factor).rounded())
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
