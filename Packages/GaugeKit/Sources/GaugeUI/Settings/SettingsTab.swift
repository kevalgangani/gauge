/// A tab of a module's Settings page.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    /// The items in the menu bar and how they look.
    case menuBar
    /// The dropdown's sections, colours and apps.
    case dropdown
    /// When items turn red and send a notification.
    case alerts
    /// Everything else the module can do.
    case options

    /// Stable identifier, equal to the raw value.
    public var id: String { rawValue }
}
