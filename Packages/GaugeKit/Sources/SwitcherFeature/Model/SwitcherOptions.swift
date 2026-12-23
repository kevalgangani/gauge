/// How the switcher shows its entries. The raw values of all these choices are what is stored.
enum SwitcherLayout: String, CaseIterable, Sendable {
    /// A grid with a picture of every window.
    case previews
    /// A row of app icons, with pictures of the marked app's windows above it.
    case icons
    /// The same with titles in place of pictures.
    case simple

    /// Whether it shows pictures of windows.
    var showsPictures: Bool { self != .simple }
}

/// How large cards and icons are.
enum PreviewSize: String, CaseIterable, Sendable {
    case small, normal, large, extraLarge
}

/// Where minimized windows go in the list.
enum MinimizedPlacement: String, CaseIterable, Sendable {
    /// By last use, like any other window.
    case normal
    /// After everything else.
    case end
    /// Not listed.
    case hidden
}

/// Which apps are listed although they have no window.
enum WindowlessApps: String, CaseIterable, Sendable {
    case none, finder, all
}

/// The display the switcher opens on.
enum PanelPlacement: String, CaseIterable, Sendable {
    /// The one with the pointer.
    case pointer
    /// The one with the menu bar, first in System Settings' arrangement.
    case menuBar
    /// The one with the window in use.
    case activeWindow
}

/// What the user wants for one app, whatever ``WindowlessApps`` says.
enum AppRule: String, CaseIterable, Sendable {
    /// Listed even with no window.
    case showWithoutWindows
    /// Listed only with a window.
    case windowsOnly
    /// Never listed.
    case never
}

/// The settings that decide what is listed, as they were when the switcher opened.
struct ListOptions: Equatable, Sendable {
    var oneEntryPerApp = false
    var showsFullscreen = true
    var minimizedPlacement = MinimizedPlacement.normal
    var hiddenAppsLikeMinimized = true
    var windowlessApps = WindowlessApps.finder
    /// Whether ⌘Tab replaces macOS's, so every running app has to stay within reach.
    var keepsEveryAppReachable = false
    var currentDisplayOnly = false
    var currentDesktopOnly = false
    var appRules: [String: AppRule] = [:]
}
