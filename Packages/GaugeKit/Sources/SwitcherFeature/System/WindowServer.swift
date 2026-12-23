import CoreGraphics
import Foundation

/// The window server's calls that Apple doesn't document: a window's Spaces, macOS's own
/// "symbolic" shortcuts and, in `WindowServer+Windows.swift`, single windows.
///
/// Each is looked up by name when first used, so a macOS without one still launches Gauge and
/// only what needs it is missing. `docs/PRIVATE_APIS.md` lists them all.
enum WindowServer {
    typealias Connection = UInt32
    private typealias CopySpaces = @convention(c) (Connection, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyDisplaySpaces = @convention(c) (Connection) -> Unmanaged<CFArray>?
    private typealias HotKeyIsEnabled = @convention(c) (Int32) -> Bool
    private typealias HotKeySetEnabled = @convention(c) (Int32, Bool) -> CGError
    private typealias HotKeyValue =
        @convention(c) (
            Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>
        ) -> CGError

    /// Every Space a window is on, showing or not. Found by asking for windows whose Spaces were
    /// known: the bits stand for the Space showing, the others, and those of other users.
    private static let everySpace: Int32 = 7

    private static let copySpaces = function("CGSCopySpacesForWindows", as: CopySpaces.self)
    private static let copyDisplaySpaces = function("CGSCopyManagedDisplaySpaces", as: CopyDisplaySpaces.self)
    private static let hotKeyIsEnabled = function("CGSIsSymbolicHotKeyEnabled", as: HotKeyIsEnabled.self)
    private static let hotKeySetEnabled = function("CGSSetSymbolicHotKeyEnabled", as: HotKeySetEnabled.self)
    private static let hotKeyValue = function("CGSGetSymbolicHotKeyValue", as: HotKeyValue.self)

    /// Gauge's connection to the window server, which most of its calls take first.
    static let connection: Connection? = function(
        "CGSMainConnectionID", as: (@convention(c) () -> Connection).self)?()

    /// The function called `name` in whichever loaded library has it, or nil.
    static func function<Function>(_ name: String, as type: Function.Type) -> Function? {
        // What <dlfcn.h> calls RTLD_DEFAULT: look in everything already loaded.
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(everywhere, name).map { unsafeBitCast($0, to: type) }
    }

    // MARK: - Spaces

    /// The Spaces `window` is on: empty when on none, as after it closed, and nil when macOS
    /// can't tell.
    static func spaces(of window: CGWindowID) -> [UInt64]? {
        guard let connection, let copySpaces else { return nil }
        let list = [NSNumber(value: window)] as CFArray
        return copySpaces(connection, everySpace, list)?.takeRetainedValue() as? [UInt64]
    }

    /// Each display with its Spaces, as ``SpaceTopology`` reads them.
    static func managedDisplaySpaces() -> [[String: Any]]? {
        guard let connection else { return nil }
        return copyDisplaySpaces?(connection)?.takeRetainedValue() as? [[String: Any]]
    }

    // MARK: - macOS's own shortcuts

    /// Whether macOS acts on its shortcut `hotKey`; nil when it can't be asked.
    static func isSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool? {
        hotKeyIsEnabled?(hotKey)
    }

    /// The keys of macOS's shortcut `hotKey`, its modifiers as `CGEventFlags` bits; nil when it
    /// has none.
    static func symbolicHotKey(_ hotKey: Int32) -> (keyCode: UInt16, modifiers: UInt32)? {
        var character: UInt16 = 0
        var keyCode: UInt16 = 0
        var modifiers: UInt32 = 0
        guard let hotKeyValue, hotKeyValue(hotKey, &character, &keyCode, &modifiers) == .success,
            keyCode != .max
        else { return nil }
        return (keyCode, modifiers)
    }

    /// Turns macOS's shortcut `hotKey` on or off until the user logs out, even past Gauge's own
    /// end. Returns whether macOS accepted it. Only ``SystemShortcutKeeper`` may call this: it
    /// keeps the record that a crash is repaired from.
    static func setSymbolicHotKey(_ hotKey: Int32, enabled: Bool) -> Bool {
        hotKeySetEnabled?(hotKey, enabled) == .success
    }
}
