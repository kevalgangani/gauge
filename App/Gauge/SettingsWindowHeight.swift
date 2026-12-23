import CoreGraphics
import GaugeCore

/// How high the Settings window is: as the user left it, or higher while a page is open that needs
/// more to be seen whole.
struct SettingsWindowHeight {
    /// A page that says how high the window has to be for it.
    struct Page {
        let id: FeatureID
        var height: CGFloat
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

    /// Whether the window is as high as the user has it.
    var isUsersOwn: Bool { given == usual }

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
            if open == nil { self.usual = now }
            isFitted = false
            return given ?? now
        }
        if let open, open.id == page.id {
            // It only grows while the page is open: it would jump with every section and process.
            let needsMore = page.height > open.height
            page.height = max(page.height, open.height)
            self.page = page
            if !needsMore && (isSameScreen || !isFitted) {
                given = now
                return now
            }
        }
        let height = max(usual, min(page.height.rounded(.up), limit))
        given = height
        isFitted = true
        return height
    }

    /// `window` made `height` high. Its title bar stays where it is, unless the window would then
    /// grow over the end of the screen, whose free part is `screen`.
    static func frame(of window: CGRect, height: CGFloat, on screen: CGRect) -> CGRect {
        var frame = window
        frame.size.height = height
        frame.origin.y = window.maxY - height
        if height > window.height { frame.origin.y = max(frame.minY, screen.minY) }
        return frame
    }
}
