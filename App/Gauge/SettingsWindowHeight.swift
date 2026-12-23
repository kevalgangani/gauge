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
    /// The height this last asked for. Another one now is the user's doing.
    private var given: CGFloat?
    /// The open page, with the most it has needed.
    private var page: Page?

    /// The height for `page`, nil for one that takes what it gets. The window is `now` high, and
    /// `limit` is what its screen has room for.
    mutating func height(for page: Page?, now: CGFloat, limit: CGFloat) -> CGFloat {
        if given.map({ abs($0 - now) >= 1 }) ?? true { usual = now }
        guard let page else {
            self.page = nil
            given = usual
            return usual
        }
        // It only grows while the page is open: it would jump with every section and process.
        if let open = self.page, open.id == page.id, page.height <= open.height { return now }
        self.page = page
        let height = max(usual, min(page.height.rounded(.up), limit))
        given = height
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
