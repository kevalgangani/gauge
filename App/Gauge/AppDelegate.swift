import AppKit
import GaugeCore
import GaugeFeatures
import GaugeUI
import HistoryKit
import HotkeyKit
import OSLog

/// Owns the app's long-lived objects and starts sampling once launch finishes.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsModel: SettingsModel
    /// State behind the Updates settings and About's "Check for Updates".
    let updatesModel: UpdatesModel
    private let updater: SparkleUpdater
    /// Shows the Welcome window on first launch and from Settings.
    let welcome: WelcomeWindowController
    /// The modules' dropdown hotkeys, registered once launch finishes.
    let dropdownHotkeys: DropdownHotkeys
    /// The App Switcher; it starts once launch finishes, if it's on.
    let appSwitcher: any SettingsTool
    /// Copies text from the screen, by its shortcut or its menu bar icon.
    let copyText: any MenuBarTool
    /// Keeps what is copied, to find and paste it again.
    let clipboard: any MenuBarTool
    private let settings: SettingsStore
    private let sampler: Sampler
    private let statusBarController: StatusBarController
    /// Which items are past their warning limit, for Settings' previews.
    var warnings: WarningStates { statusBarController.warnings }
    /// Sends the notifications of items whose "Notify Me" is on.
    private let alerts: AlertCenter
    /// Whether macOS lets Gauge show them, for Settings.
    let alertPermission: AlertPermission
    /// Records history in the background. It opens its store off the main actor, and only
    /// while history is on, so it may not be available yet (`isAvailable`).
    let historyRecorder: HistoryRecorder
    /// Waits up to 2 s for what is still being saved when Gauge quits.
    private let terminationFlush = TerminationFlush(timeout: .seconds(2))

    private nonisolated static let logger = Log.logger(category: "history")

    override init() {
        let settings = SettingsStore()
        let features = FeatureRegistry.makeAll(migrating: .standard)
        let sampler = Sampler(interval: settings.updateFrequency.interval)
        let historyRecorder = HistoryRecorder(
            sources: features, isEnabled: settings.keepsHistory,
            openStore: { await Self.openHistoryStore() },
            deleteFiles: { try await Self.deleteHistoryFiles() })
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, historyRecorder: historyRecorder,
            isWaitingForWelcome: !settings.hasSeenWelcome && !TestHost.isRunning)
        self.sampler = sampler
        self.statusBarController = controller
        let copyText = FeatureRegistry.makeCopyText()
        self.copyText = copyText
        let clipboard = FeatureRegistry.makeClipboard(
            directory: Self.clipboardDirectory(), giveBackFocus: { [weak controller] in controller?.giveBackFocus() },
            openSettings: { [weak controller] in controller?.openTool("tool.clipboard") })
        self.clipboard = clipboard
        let tools = [copyText, clipboard]
        let hotkeys = DropdownHotkeys(
            featureIDs: features.map(\.featureID),
            shortcuts: features.flatMap(\.shortcuts) + tools.flatMap(\.shortcuts))
        hotkeys.answerShortcutTexts(of: features)
        self.dropdownHotkeys = hotkeys
        self.historyRecorder = historyRecorder
        self.appSwitcher = FeatureRegistry.makeAppSwitcher()
        let settingsModel = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: historyRecorder)
        settingsModel.toolShortcuts = tools.flatMap { tool in
            tool.shortcuts.map { .init(shortcut: $0, appearance: .tool(tool.menuBarID), toolName: tool.menuBarTitle) }
        }
        self.settingsModel = settingsModel
        let notifier = Self.makeAlertNotifier()
        self.alerts = AlertCenter(controller: controller, notifier: notifier)
        self.alertPermission = AlertPermission(provider: notifier)
        controller.onItemsChange = { [weak settingsModel] in settingsModel?.refreshEntries() }
        settingsModel.serveMenuBar()
        self.settings = settings
        self.welcome = WelcomeWindowController {
            WelcomeModel(
                settingsModel: settingsModel, settings: settings, loginItem: SystemLoginItem(),
                unavailableItemIDs: Self.welcomeDemoUnavailableItemIDs)
        }
        let updater = SparkleUpdater()
        self.updater = updater
        self.updatesModel = UpdatesModel(
            updater: updater, isConfigured: UpdateConfiguration.isConfigured, appVersion: AboutPane.version)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            applyDemoAppearance()
        #endif
        if !TestHost.isRunning {
            statusBarController.tools = [copyText, clipboard]
            settingsModel.refreshEntries()
            setClipboardHotkeysOnceOn()
        }
        if statusBarController.isWaitingForWelcome {
            // First launch: the menu bar items appear when the user finishes Welcome.
            welcome.show()
        } else {
            statusBarController.reload()
        }
        alerts.start(sampler: sampler) { [weak settingsModel] in settingsModel?.open($0) }
        sampler.start()
        if !TestHost.isRunning {
            appSwitcher.apply()
            clipboard.apply()
        }
        dropdownHotkeys.register { [weak statusBarController] featureID in
            statusBarController?.toggleDropdown(featureID: featureID)
        } toggleCombined: { [weak statusBarController] in
            statusBarController?.toggleCombinedDropdown()
        }
        // Only modules whose hotkey can open a dropdown (and Combined while shown) keep it,
        // updated whenever the menu bar changes.
        statusBarController.onShownModulesChange = { [weak dropdownHotkeys] modules, combined in
            dropdownHotkeys?.activate(modules: modules, combined: combined)
        }
        statusBarController.reportShownModules()
        historyRecorder.start(sampler: sampler)
        updater.start()
        observeSleepAndWake()
        if TestHost.isRunning { TestHost.leavesMenuBar(of: statusBarController) }
    }

    /// Gives Clipboard's shortcuts their keys the first time it is on. Not under unit tests, as they are saved.
    private func setClipboardHotkeysOnceOn() {
        DefaultToolHotkeys.whenOn { [clipboard] in
            clipboard.isEnabled
        } run: { [dropdownHotkeys, appSwitcher] in
            DefaultToolHotkeys.setOnce(
                store: HotkeyCenter.shared, defaults: .standard, names: dropdownHotkeys.names,
                inUse: FeatureRegistry.ownHotkeys(of: appSwitcher))
            dropdownHotkeys.refresh()
        }
    }

    /// Notifications through macOS, or none at all under unit tests, which must neither show one
    /// nor ask for the permission.
    static func makeAlertNotifier() -> any AlertNotifying {
        TestHost.isRunning ? SilentAlertNotifier() : SystemAlertNotifier()
    }

    /// `-welcome.unavailableItems fans,battery` (DEBUG builds only) makes the Welcome window
    /// treat those items as missing on this Mac, to see the greyed-out rows.
    private static var welcomeDemoUnavailableItemIDs: Set<String> {
        #if DEBUG
            let ids = UserDefaults.standard.string(forKey: "welcome.unavailableItems") ?? ""
            return Set(ids.split(separator: ",").map(String.init))
        #else
            return []
        #endif
    }

    #if DEBUG
        /// `-gauge.appearance dark` or `light` (DEBUG builds only) shows Gauge's windows in
        /// that appearance whatever the system setting, for screenshots.
        private func applyDemoAppearance() {
            switch UserDefaults.standard.string(forKey: "gauge.appearance") {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
        }
    #endif

    /// Opens the store in Application Support off the main actor, or returns nil (logged) if it
    /// can't be opened. Nil under unit tests, so they never create or change the user's history.
    private nonisolated static func openHistoryStore() async -> (any HistoryStoring)? {
        guard !TestHost.isRunning else { return nil }
        return await Task.detached(priority: .utility) { () -> HistoryStore? in
            do {
                return try HistoryStore(directory: historyDirectory())
            } catch {
                logger.error("Couldn't open history; not recording: \(String(describing: error), privacy: .public)")
                return nil
            }
        }.value
    }

    /// Deletes history files left on disk when no store is open (history was off at launch, or
    /// the store couldn't be opened), off the main actor. Does nothing under unit tests.
    private nonisolated static func deleteHistoryFiles() async throws {
        guard !TestHost.isRunning else { return }
        try await Task.detached(priority: .utility) {
            try HistoryStore.deleteFiles(in: historyDirectory())
        }.value
    }

    /// `~/Library/Application Support/<bundle id>`, created if needed.
    private nonisolated static func historyDirectory() throws -> URL {
        let applicationSupport = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return HistoryLocation.directory(
            applicationSupport: applicationSupport, bundleID: Bundle.main.bundleIdentifier)
    }

    /// The folder where Clipboard keeps what is copied, beside the history. Nil under unit tests, so they never read
    /// the user's clipboard or open what was saved of it, and (logged) if there can be none.
    private nonisolated static func clipboardDirectory() -> URL? {
        guard !TestHost.isRunning else { return nil }
        do {
            // not a text: a folder
            return try historyDirectory().appendingPathComponent("Clipboard", isDirectory: true)
        } catch {
            logger.error("No folder for the clipboard: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(
            self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func systemWillSleep(_ notification: Notification) {
        Task { await historyRecorder.systemWillSleep() }
    }

    @objc private func systemDidWake(_ notification: Notification) {
        historyRecorder.systemDidWake()
    }

    /// Leaves the menu bar, and writes buffered history and the last copy before quitting, waiting at most 2 s.
    /// The reply always comes on a later turn of the run loop, which `leaveMenuBar` needs.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        statusBarController.leaveMenuBar()
        return terminationFlush.begin(
            flush: { [historyRecorder, copyText, clipboard] in
                await Self.flush([copyText, clipboard]) { await historyRecorder.flush() }
            },
            reply: { NSApp.reply(toApplicationShouldTerminate: true) })
    }

    /// Has `tools` and the history save what they still have to, all at once: each has the whole time.
    static func flush(_ tools: [any MenuBarTool], history: @MainActor () async -> Void) async {
        let flushes = tools.map { tool in Task { await tool.flush() } }
        await history()
        for flush in flushes { await flush.value }
    }

    /// Opening Gauge again (Finder, Spotlight, the Dock) shows Settings, so the user can
    /// always get back in even with every menu bar item hidden. While Welcome is open it comes
    /// forward instead: on first launch nothing is in the menu bar yet.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if welcome.isShowing {
            welcome.show()
        } else {
            statusBarController.openSettings()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        historyRecorder.stop()
        alerts.stop()
        sampler.stop()
    }
}
