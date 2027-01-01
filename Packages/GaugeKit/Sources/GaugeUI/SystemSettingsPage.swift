import AppKit
import GaugeCore

/// A page of macOS's System Settings that Gauge leads to. Its address is macOS's own, and nothing is
/// sent anywhere.
public struct SystemSettingsPage: Sendable, Equatable {
    /// Battery.
    public static let battery = Self("com.apple.Battery-Settings.extension")
    /// Bluetooth.
    public static let bluetooth = Self("com.apple.BluetoothSettings")
    /// Network.
    public static let network = Self("com.apple.Network-Settings.extension")
    /// Sound.
    public static let sound = Self("com.apple.Sound-Settings.extension")
    /// Privacy & Security › Accessibility.
    public static let accessibility = privacy("Accessibility")  // not a text: part of the address.
    /// Privacy & Security › Screen & System Audio Recording.
    public static let screenRecording = privacy("ScreenCapture")
    /// The same page, at the apps that may record the sound alone.
    public static let audioRecording = privacy("AudioCapture")
    /// Privacy & Security › Location Services.
    public static let location = privacy("LocationServices")
    /// Privacy & Security › Paste from Other Apps.
    public static let pasteboard = privacy("Pasteboard")  // not a text: part of the address.

    /// Notifications, at the app with `bundleID` when there is one.
    public static func notifications(bundleID: String?) -> Self {
        Self("com.apple.Notifications-Settings.extension" + (bundleID.map { "?id=\($0)" } ?? ""))
    }

    private static func privacy(_ list: String) -> Self { Self("com.apple.preference.security?Privacy_\(list)") }

    private let address: String

    private init(_ address: String) {
        self.address = address
    }

    var url: URL? { URL(string: "x-apple.systempreferences:\(address)") }

    /// Opens an address, and an app by its bundle identifier. Tests only note them.
    @MainActor static var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    @MainActor static var openApp: (String) -> Void = { ApplicationOpener.open(bundleIdentifier: $0) }

    /// Opens the page, or System Settings itself when macOS can't open the page.
    @MainActor public func open() {
        if let url, Self.openURL(url) { return }
        Log.logger(category: "ui").error("Couldn't open \(address, privacy: .public); opening System Settings")
        Self.openApp("com.apple.systempreferences")
    }
}
