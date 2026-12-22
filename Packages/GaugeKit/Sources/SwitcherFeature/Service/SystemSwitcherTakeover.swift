import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Turns macOS's own ⌘Tab and ⌘` off while Gauge's switcher uses those keys, and back on
/// when it stops. macOS handles them before any app sees them, so they can't be taken over
/// another way. Which shortcuts are turned off is saved first, so a crash is repaired at the
/// next launch.
@MainActor
final class SystemSwitcherTakeover {
    /// macOS's numbers for "switch apps", "switch apps backwards", "next window" and
    /// "previous window".
    static let candidateHotKeys: [Int32] = [1, 2, 27, 220]

    private let defaults: UserDefaults
    /// Turns a shortcut on or off; false when macOS refused.
    private let setHotKey: (Int32, Bool) -> Bool
    private(set) var suppressed: [Int32] = []

    private static let markerKey = "switcher.suppressedSystemShortcuts"

    init(
        defaults: UserDefaults = .standard,
        setHotKey: @escaping (Int32, Bool) -> Bool = { WindowServer.setSymbolicHotKey($0, enabled: $1) }
    ) {
        self.defaults = defaults
        self.setHotKey = setHotKey
    }

    /// Gives back shortcuts a crash left off. Call once at launch. Only Gauge's own shortcut
    /// numbers are read from the record, and any macOS refused to turn back on stay in it for
    /// the next launch.
    func repairAfterCrash() {
        let saved = defaults.array(forKey: Self.markerKey) ?? []
        let left = saved.compactMap { ($0 as? Int).flatMap(Int32.init(exactly:)) }
            .filter(Self.candidateHotKeys.contains)
        record(left.filter { !setHotKey($0, true) })
    }

    /// Turns off the macOS shortcuts that use the same keys as `shortcuts`, and gives back any
    /// that no longer clash.
    func suppress(matching shortcuts: [SwitcherShortcut]) {
        let wanted = Self.candidateHotKeys.filter { hotKey in
            guard WindowServer.isSymbolicHotKeyEnabled(hotKey) == true || suppressed.contains(hotKey),
                let value = WindowServer.symbolicHotKey(hotKey)
            else { return false }
            return Self.clashes(keyCode: value.keyCode, carbonModifiers: value.modifiers, with: shortcuts)
        }
        guard wanted != suppressed else { return }
        defaults.set((Set(suppressed).union(wanted)).map(Int.init), forKey: Self.markerKey)
        // A shortcut macOS won't turn back on is still off, so it stays recorded.
        let stillOff = suppressed.filter { !wanted.contains($0) && !setHotKey($0, true) }
        let turnedOff = wanted.filter { suppressed.contains($0) || setHotKey($0, false) }
        suppressed = turnedOff + stillOff
        record(suppressed)
    }

    /// Gives every shortcut back to macOS. Any it refused stay recorded, so the next launch
    /// tries again.
    func restore() {
        let stillOff = suppressed.filter { !setHotKey($0, true) }
        suppressed = []
        record(stillOff)
    }

    private func record(_ hotKeys: [Int32]) {
        if hotKeys.isEmpty {
            defaults.removeObject(forKey: Self.markerKey)
        } else {
            defaults.set(hotKeys.map(Int.init), forKey: Self.markerKey)
        }
    }

    /// Whether a macOS shortcut uses the same key as one of `shortcuts`, with the same
    /// modifiers or with Shift added (the backwards direction).
    nonisolated static func clashes(keyCode: UInt16, carbonModifiers: UInt32, with shortcuts: [SwitcherShortcut])
        -> Bool
    {
        let modifiers = SwitcherShortcut.Modifiers(carbon: carbonModifiers)
        return shortcuts.contains { shortcut in
            shortcut.keyCode == keyCode
                && (modifiers == shortcut.modifiers
                    || (shortcut.shiftGoesBack && modifiers == shortcut.modifiers.union(.shift)))
        }
    }
}

/// Watches for moments the switcher must step aside: a password field turned on Secure Input
/// (macOS then keeps keys from every app), or a game owns the display.
@MainActor
final class SwitcherConditions {
    /// Called when a condition changes; true when the switcher should step aside.
    var onChange: ((Bool) -> Void)?
    /// Called after each check, about once a second.
    var onTick: (() -> Void)?
    private(set) var isSecureInputOn = false
    private(set) var isGameInFront = false
    private var timer: Timer?
    private let secureInput: @MainActor () -> Bool
    private let game: @MainActor () -> Bool

    /// The conditions as macOS reports them; tests pass their own.
    init(
        secureInput: @escaping @MainActor () -> Bool = { IsSecureEventInputEnabled() },
        game: @escaping @MainActor () -> Bool = { SwitcherConditions.frontAppOwnsDisplay() }
    ) {
        self.secureInput = secureInput
        self.game = game
    }

    var shouldStepAside: Bool { isSecureInputOn || isGameInFront }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func check() {
        let wasAside = shouldStepAside
        isSecureInputOn = secureInput()
        isGameInFront = game()
        if shouldStepAside != wasAside { onChange?(shouldStepAside) }
        onTick?()
    }

    private static func frontAppOwnsDisplay() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
            front != ProcessInfo.processInfo.processIdentifier,
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return false }
        let windows = info.compactMap { row -> ScreenWindow? in
            guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == front,
                let dictionary = row[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary)
            else { return nil }
            return ScreenWindow(
                layer: (row[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                alpha: (row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1, bounds: bounds)
        }
        let displays = NSScreen.screens.compactMap { screen -> CGRect? in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                .map { CGDisplayBounds($0.uint32Value) }
        }
        return WindowRules.ownsDisplay(windows: windows, displays: displays)
    }
}
