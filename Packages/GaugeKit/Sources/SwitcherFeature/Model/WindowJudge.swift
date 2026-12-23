import CoreGraphics

/// Tells the windows a person would name from the many other surfaces apps make: menus,
/// tooltips, palettes, shadows, and windows that were closed but not thrown away.
///
/// An app describes its windows through Accessibility, but only those on the Spaces showing, and
/// not while it hangs. macOS lists every surface but not what it is. So what the app says
/// decides, and macOS's list fills the gaps with stricter conditions.
struct WindowJudge {
    /// The displays, with the origin at the top left of the first one.
    let displays: [CGRect]
    /// Whether macOS's list gives names, which needs Screen Recording permission. Real windows
    /// nearly always have one then, other surfaces rarely.
    let namesAreReadable: Bool

    /// The smallest window: a title bar with its three buttons is about 54 by 28 points.
    static let smallestWindow = CGSize(width: 50, height: 28)
    /// The smallest surface taken for a window without the app calling it one. Larger than
    /// tooltips, toolbar strips and drag images.
    static let smallestUnconfirmed = CGSize(width: 100, height: 100)
    /// Below this a surface can't be made out against what is behind it.
    static let faintest = 0.05
    /// More than the strip beside a MacBook's camera, which is some 30 to 40 points high with the
    /// scaling macOS offers, and less than a menu bar with a toolbar below it.
    static let cameraStrip: CGFloat = 50

    /// What is known about one window or surface.
    struct Evidence {
        /// It in macOS's list, which may leave out windows on other Spaces.
        var surface: Surface?
        /// It as its app describes it; nil when the app hasn't mentioned it.
        var facts: WindowFacts?
        var app: RunningApp
        /// Whether its app has answered at all.
        var appHasAnswered = true
        /// Whether its app has mentioned another window that is on screen.
        var appShowsOtherWindows = false
        /// Its Spaces; nil when macOS can't tell.
        var spaces: [UInt64]?
        /// Whether one of its Spaces is showing.
        var isOnVisibleSpace = true
        /// Whether one of its Spaces belongs to a fullscreen app.
        var isOnFullscreenSpace = false
    }

    /// Whether to list it.
    func isWindow(_ evidence: Evidence) -> Bool {
        // A closed window that its app keeps for later is on no Space.
        if let spaces = evidence.spaces, spaces.isEmpty { return false }
        if let surface = evidence.surface, surface.opacity < Self.faintest { return false }
        if let facts = evidence.facts { return isWindow(facts, evidence) }
        guard let surface = evidence.surface else { return false }
        return isWindow(surface, evidence)
    }

    /// Whether `frame` covers one of the displays, as a game or a video in full does.
    func fillsDisplay(_ frame: CGRect) -> Bool {
        displays.contains { frame.contains($0) }
    }

    /// Whether `frame` covers one of the displays, perhaps but for the strip beside the camera,
    /// which fullscreen windows normally leave free.
    private func fillsBelowCamera(_ frame: CGRect) -> Bool {
        displays.contains { frame.contains($0.divided(atDistance: Self.cameraStrip, from: .minYEdge).remainder) }
    }

    /// Whether it is worth finding out which Spaces it is on, which means asking the window
    /// server again for each: the strips and tiny surfaces most apps make by the dozen aren't.
    func isWorthAskingAbout(_ evidence: Evidence) -> Bool {
        guard evidence.facts == nil, let surface = evidence.surface else { return true }
        return couldBeWindow(surface)
    }

    /// Judges a window its app has described.
    private func isWindow(_ facts: WindowFacts, _ evidence: Evidence) -> Bool {
        guard facts.kind != .other else { return false }
        // Whatever can be put in the Dock is worth getting back, and has no useful size there.
        if facts.isMinimized { return true }
        guard let frame = evidence.surface?.frame ?? facts.frame, isAtLeast(Self.smallestWindow, frame) else {
            return false
        }
        // No palette or dialog has a Space of its own, whatever the app calls it.
        if facts.isFullscreen { return true }
        if fillsDisplay(frame), facts.kind != .dialog { return true }
        guard (evidence.surface?.level ?? 0) == 0 else { return false }
        switch facts.kind {
        case .standard: return true
        case .dialog: return facts.canMinimize || (evidence.app.isHidden && facts.hasCloseButton)
        case .unknown: return isAtLeast(Self.smallestUnconfirmed, frame)
        case .floating, .other: return false
        }
    }

    /// Judges a surface its app hasn't described: the app is busy, the surface is on another
    /// Space, or the app draws its own windows and says nothing about them.
    private func isWindow(_ surface: Surface, _ evidence: Evidence) -> Bool {
        guard couldBeWindow(surface) else { return false }
        let fillsItsSpace = evidence.isOnFullscreenSpace && fillsBelowCamera(surface.frame)
        guard surface.level == 0 || fillsItsSpace || fillsDisplay(surface.frame) else { return false }
        if surface.isOnScreen {
            // Beside windows the app does describe, it is only a helper of theirs.
            return !evidence.appHasAnswered || !evidence.appShowsOtherWindows
        }
        // Off screen without a name is nearly always a helper, unless names can't be read or it
        // fills a fullscreen Space.
        let isNamed = surface.name?.isEmpty == false || fillsItsSpace
        if !evidence.isOnVisibleSpace { return isNamed || !namesAreReadable }
        // Its Space is showing but it isn't: minimized, or its app is hidden. An app that has
        // answered would have mentioned it.
        guard !evidence.appHasAnswered else { return false }
        return isNamed || (evidence.app.isHidden && !namesAreReadable)
    }

    /// Whether it might be a window on some Space or other.
    private func couldBeWindow(_ surface: Surface) -> Bool {
        isAtLeast(Self.smallestUnconfirmed, surface.frame)
            && (surface.level == 0 || (surface.level > 0 && fillsBelowCamera(surface.frame)))
    }

    private func isAtLeast(_ size: CGSize, _ frame: CGRect) -> Bool {
        frame.width >= size.width && frame.height >= size.height
    }
}
