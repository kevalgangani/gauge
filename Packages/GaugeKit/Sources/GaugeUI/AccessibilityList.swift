import Foundation

/// The list in System Settings › Privacy & Security with the apps that may see and press keys and control other
/// apps. macOS has renamed it twice, and somebody told to look for the old name can't find it.
/// ``SystemSettingsPage/accessibility`` opens it.
public enum AccessibilityList {
    /// What this Mac's macOS calls it.
    public static var name: LocalizedStringResource { name(on: ProcessInfo.processInfo.operatingSystemVersion) }

    /// What macOS calls it in `version`.
    public static func name(on version: OperatingSystemVersion) -> LocalizedStringResource {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): LocalizedStringResource("Accessibility", bundle: .gaugeUI)
        case (27, ...2): LocalizedStringResource("Device Control and Data Access", bundle: .gaugeUI)
        default: LocalizedStringResource("System & App Protection Override", bundle: .gaugeUI)
        }
    }
}
