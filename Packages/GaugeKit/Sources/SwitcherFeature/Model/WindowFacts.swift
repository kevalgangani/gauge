import CoreGraphics
import Foundation

/// An app with a Dock icon, or Gauge itself while it has a window.
struct RunningApp: Hashable, Sendable {
    let pid: pid_t
    /// Nil for programs without a bundle, such as Windows apps run by Wine.
    let bundleID: String?
    let name: String
    /// Whether the user hid it, with ⌘H for example.
    var isHidden = false

    /// Finder can be listed on its own, and is never quit: it draws the desktop.
    static let finderID = "com.apple.finder"
    var isFinder: Bool { bundleID == Self.finderID }
}

/// One surface in macOS's own list of everything on screen and off it. Most aren't windows.
struct Surface: Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    /// How far above ordinary windows, which are at 0, it is kept.
    let level: Int
    /// Where it is, with the origin at the top left of the first display.
    let frame: CGRect
    var opacity: Double = 1
    let isOnScreen: Bool
    /// Its title. Nil without Screen Recording permission, and mostly for surfaces that aren't windows.
    var name: String?
}

/// What an app says about one of its windows through Accessibility.
struct WindowFacts: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case standard
        /// A dialog. Hidden apps' and minimized windows say this too, whatever they are.
        case dialog
        /// A palette or panel that floats above the app's own windows.
        case floating
        /// The app doesn't say, as games and some audio apps don't.
        case unknown
        /// A sheet, a system dialog, or no window at all.
        case other
    }

    let id: CGWindowID
    var kind: Kind
    var title: String
    var frame: CGRect?
    var isMinimized = false
    var isFullscreen = false
    var canMinimize = false
    var hasCloseButton = false

    /// These facts, just read, with the kind known before when the window can't say it now:
    /// while minimized or in a hidden app, every window says it is a dialog.
    func keepingKind(of earlier: WindowFacts?, appIsHidden: Bool) -> WindowFacts {
        guard let earlier, kind == .dialog, earlier.kind != .dialog, isMinimized || appIsHidden else { return self }
        var facts = self
        facts.kind = earlier.kind
        return facts
    }
}

/// What one process has said about its windows.
struct AppReport: Equatable, Sendable {
    /// Whether it has answered at all. A busy app hasn't, which doesn't mean it has no windows.
    var hasAnswered = false
    var windows: [CGWindowID: WindowFacts] = [:]
    /// The window its typing goes to.
    var focused: CGWindowID?
}
