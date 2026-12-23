import AppKit
import SwiftUI
import SystemKit

/// Words the views share.
enum SoundText {
    /// What stands in a volume's place while the device or the app is muted.
    static var muted: String { String(localized: "Muted", bundle: .module) }

    /// How a device connects; nil when there's nothing useful to say.
    static func connection(_ transport: AudioTransport) -> LocalizedStringResource? {
        switch transport {
        case .builtIn: LocalizedStringResource("Built-in", bundle: .soundFeature)
        case .usb: .verbatim("USB")
        case .bluetooth: .verbatim("Bluetooth")
        case .airPlay: .verbatim("AirPlay")
        case .hdmi: .verbatim("HDMI")
        case .displayPort: .verbatim("DisplayPort")
        case .thunderbolt: .verbatim("Thunderbolt")
        case .virtual: LocalizedStringResource("Virtual", bundle: .soundFeature)
        case .aggregate: LocalizedStringResource("Aggregate", bundle: .soundFeature)
        case .other: nil
        }
    }
}

/// The pages of System Settings that Sound leads to.
enum SoundSystemSettings: String {
    case sound = "com.apple.Sound-Settings.extension"
    case audioRecording = "com.apple.preference.security?Privacy_AudioCapture"
    case accessibility = "com.apple.preference.security?Privacy_Accessibility"

    /// Opens the page; false when macOS can't.
    @MainActor @discardableResult func open() -> Bool {
        URL(string: "x-apple.systempreferences:\(rawValue)").map(NSWorkspace.shared.open) ?? false
    }
}
