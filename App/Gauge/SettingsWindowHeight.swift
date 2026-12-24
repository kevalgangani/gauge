import CoreGraphics
import GaugeCore

/// How high the Settings window is: as the user left it, or higher while a page is open that needs
/// more to be seen whole.
struct SettingsWindowHeight {
    /// A page that says how high the window has to be for it.
    struct Page {
        let id: FeatureID
        var height: CGFloat
        /// Whether it has just come and may still find that it needs less than it said.
        var isSettling = false
    }

    /// The height without such a page: the one the window opened with, or the user gave it.
    private var usual: CGFloat = 0
    /// The height the window had when this was last asked. Another one now is the user's doing, or
    /// macOS's.
    private var given: CGFloat?
    /// What the window's screen had room for then.
    private var limit: CGFloat = 0
    /// The open page, with the most it has needed.
    private var page: Page?
    /// Whether the window has the height for that page, and not one the user gave it since.
    private var isFitted = false
    /// The frame the window was given last. Another one now is the user's doing, or macOS's.
    private var placed: CGRect?
    /// How far above the user's own place the window was put, for want of room below it.
    private var lift: CGFloat = 0

    /// Whether the window is as high as the user has it.
    var isUsersOwn: Bool { given == usual }

    /// The frame to keep for the next launch, of a window that is at `frame`: none while a page has made it
    /// higher. One that is lower only because its screen has no more room keeps the user's height.
    func frameToKeep(of frame: CGRect) -> CGRect? {
        if isUsersOwn { return frame }
        guard page == nil else { return nil }
        return CGRect(x: frame.minX, y: frame.maxY - lift - usual, width: frame.width, height: usual)
    }

    /// The height for `page`, nil for one that takes what it gets. The window is `now` high, and
    /// `limit` is what its screen has room for.
    mutating func height(for page: Page?, now: CGFloat, limit: CGFloat) -> CGFloat {
        let isAsGiven = given.map { abs($0 - now) < 1 } ?? false
        // macOS makes a window lower itself when its screen gets too small for it.
        let isMadeLower = isFitted && !isAsGiven && limit < self.limit && now < given ?? 0
        let isSameScreen = limit == self.limit
        self.limit = limit
        if !isAsGiven && !isMadeLower {
            usual = now
            isFitted = false
        }
        // The user's own height can be too much for a smaller screen, but is kept for later.
        let usual = min(usual, max(limit, now))
        let open = self.page
        self.page = page
        guard var page else {
            given = open == nil ? now : usual
            isFitted = false
            return given ?? now
        }
        if let open, open.id == page.id {
            // It only grows while the page is open: it would jump with every section and process.
            let needsMore = page.height > open.height
            let isCorrected = page.isSettling && isFitted && page.height < open.height
            if !isCorrected { page.height = max(page.height, open.height) }
            self.page = page
            if !needsMore && !isCorrected && (isSameScreen || !isFitted) {
                given = now
                return now
            }
        }
        let height = max(usual, min(page.height.rounded(.up), limit))
        given = height
        isFitted = true
        return height
    }

    /// `window` made `height` high. Its title bar stays where the user has it, unless a window grown for
    /// a page would then reach over the end of the screen, whose free part is `screen`: that one is
    /// moved up, and back down as soon as it takes less room, if the user hasn't moved it since.
    mutating func frame(of window: CGRect, height: CGFloat, on screen: CGRect) -> CGRect {
        if placed.map({ !$0.isAbout(window) }) ?? true { lift = 0 }
        let top = window.maxY - lift
        var frame = window
        frame.size.height = height
        frame.origin.y = top - height
        if height > window.height || (lift > 0 && !isUsersOwn) { frame.origin.y = max(frame.minY, screen.minY) }
        lift = frame.maxY - top
        placed = frame
        return frame
    }
}

extension CGRect {
    /// Whether it is the same as `other`, but for the part of a point that AppKit may round.
    fileprivate func isAbout(_ other: CGRect) -> Bool {
        abs(minX - other.minX) < 1 && abs(minY - other.minY) < 1 && abs(width - other.width) < 1
            && abs(height - other.height) < 1
    }
}
