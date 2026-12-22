import AppKit
import Foundation
import Testing

@testable import SwitcherFeature

/// A key watcher that only records what it was asked.
private final class FakeKeyWatcher: KeyWatching {
    var isAllowed = true
    /// Whether macOS still delivers keys to it.
    var isAlive = true
    private(set) var isRunning = false
    private(set) var startCount = 0
    private(set) var currentMode = KeyTap.Mode.closed

    func set(shortcuts: SwitcherShortcuts) {}
    func set(mode: KeyTap.Mode) { currentMode = mode }
    func start() -> Bool {
        startCount += 1
        isRunning = isAllowed
        return isRunning
    }
    func stop() {
        isRunning = false
        currentMode = .closed
    }
    func keepAlive() -> Bool { isRunning && isAlive }
}

/// Pins when the switcher records shortcuts, and that it follows its Accessibility permission.
/// No real key or macOS shortcut is touched.
@Suite(.serialized) @MainActor
final class AppSwitcherTests {
    private nonisolated static let suiteName = "test.gauge.AppSwitcherTests"
    private static let markerKey = "switcher.suppressedSystemShortcuts"

    private let defaults: UserDefaults
    private let tap = FakeKeyWatcher()
    private var send: ((KeyTapEvent) -> Void)?
    private var isTrusted = true
    private var isSecureInputOn = false
    private var turnedOn: [Int32] = []

    init() throws {
        // The switcher asks `NSApp` for its windows; a package test has no app until it's used.
        _ = NSApplication.shared
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    isolated deinit { defaults.removePersistentDomain(forName: Self.suiteName) }

    private func switcher() -> AppSwitcher {
        let preferences = SwitcherPreferences(defaults: defaults)
        preferences.isEnabled = true
        preferences.replacesSystemSwitcher = false
        return AppSwitcher(
            preferences: preferences,
            takeover: SystemSwitcherTakeover(defaults: defaults) { [weak self] hotKey, enabled in
                if enabled { self?.turnedOn.append(hotKey) }
                return true
            },
            conditions: SwitcherConditions(
                secureInput: { [weak self] in self?.isSecureInputOn ?? false }, game: { false }),
            isTrusted: { [weak self] in self?.isTrusted ?? false },
            makeTap: { [weak self, tap] _, handler in
                self?.send = handler
                return tap
            })
    }

    private func running() -> AppSwitcher {
        let switcher = switcher()
        switcher.apply()
        return switcher
    }

    // MARK: - Recording

    @Test func recordingSavesTheShortcutAndStops() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        switcher.startRecording(.apps)
        #expect(tap.currentMode == .recording)
        send?(.recorded(.windowsDefault))
        #expect(switcher.preferences.appsShortcut == .windowsDefault)
        #expect(switcher.recordingField == nil)
    }

    @Test func escapeEndsRecording() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        switcher.startRecording(.apps)
        send?(.recordingCancelled)
        #expect(switcher.recordingField == nil)
        #expect(tap.currentMode == .closed)
    }

    /// Recording takes every key pressed anywhere, so it must not outlast the Settings window.
    @Test(arguments: [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification])
    func leavingSettingsEndsRecording(_ name: Notification.Name) {
        let switcher = running()
        defer { switcher.isEnabled = false }
        switcher.startRecording(.apps)
        NotificationCenter.default.post(name: name, object: nil)
        #expect(switcher.recordingField == nil)
        #expect(tap.currentMode == .closed)
    }

    @Test func recordingDoesNotStartWithoutAKeyWatcher() {
        tap.isAllowed = false
        let switcher = running()
        defer { switcher.isEnabled = false }
        switcher.startRecording(.apps)
        #expect(switcher.recordingField == nil)
        #expect(tap.currentMode == .closed)
    }

    @Test func aPasswordFieldEndsRecording() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        switcher.startRecording(.apps)
        isSecureInputOn = true
        switcher.conditions.check()
        #expect(switcher.recordingField == nil)
        #expect(!tap.isRunning)
    }

    // MARK: - Accessibility

    @Test func losingAccessibilityStopsTheWatcherAndGettingItBackStartsIt() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        #expect(!switcher.needsAccessibility)
        isTrusted = false
        switcher.checkKeyWatcher()
        #expect(switcher.needsAccessibility)
        #expect(!tap.isRunning)
        isTrusted = true
        switcher.checkKeyWatcher()
        #expect(!switcher.needsAccessibility)
        #expect(tap.isRunning)
    }

    @Test func aWatcherMacOSSwitchedOffIsReplaced() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        tap.isAlive = false
        switcher.checkKeyWatcher()
        #expect(!switcher.needsAccessibility)
        #expect(tap.startCount == 2)
    }

    @Test func theCheckLeavesAPausedSwitcherAlone() {
        let switcher = running()
        defer { switcher.isEnabled = false }
        isSecureInputOn = true
        switcher.conditions.check()
        switcher.checkKeyWatcher()
        #expect(!switcher.needsAccessibility)
        #expect(tap.startCount == 1)
    }

    // MARK: - Launch

    /// The app's own unit tests create a switcher and never start it. The record belongs to
    /// the Gauge the developer is running.
    @Test func macOSShortcutsAreRepairedAtLaunchAndNotBefore() {
        defaults.set([1, 2], forKey: Self.markerKey)
        let switcher = switcher()
        #expect(turnedOn.isEmpty)
        #expect(defaults.array(forKey: Self.markerKey) as? [Int] == [1, 2])
        switcher.preferences.isEnabled = false
        switcher.apply()
        #expect(turnedOn == [1, 2])
        #expect(defaults.object(forKey: Self.markerKey) == nil)
    }
}
