import CoreGraphics
import Foundation

/// What stands in the Dock, to estimate how wide it is. macOS tells only how high.
///
/// It knows of no windows in the Dock and of no magnification.
struct DockTiles: Equatable {
    /// Measured with icons of 98 pt: what an icon and a separator take, the room at both ends together, and the height
    /// macOS keeps free for the Dock.
    private static let measured = (size: 98.0, icon: 1.04, separator: 0.47, ends: 16.0, height: 124.0)
    private static let finder = "com.apple.finder"
    /// The smallest icons macOS makes.
    private static let smallest = 16.0

    private let icons: Int
    private let separators: Int
    /// How large an icon is set to be; nil when that can't be told.
    private let size: CGFloat?

    /// By the Dock's settings and the bundle ids of the apps that run and have an icon there. Nil when the settings
    /// don't say what is kept in the Dock.
    init?(setting: (String) -> Any?, running: [String?]) {
        guard let apps = setting("persistent-apps") as? [Any], let others = setting("persistent-others") as? [Any],
            let recent = (setting("recent-apps") ?? [Any]()) as? [Any]
        else { return nil }
        let showsRecent = (setting("show-recents") as? NSNumber)?.boolValue ?? true
        let inDock = Set(apps.compactMap(Self.bundleID) + [Self.finder])
        // Those that are there only because they run or ran.
        let passing = (showsRecent ? recent.map(Self.bundleID) : []) + running
        let passingIDs = Set(passing.compactMap(\.self)).subtracting(inDock)
        let passingCount = passingIDs.count + passing.count { $0 == nil }
        // Finder and Trash are always there.
        icons = 2 + apps.count + others.count + passingCount
        separators = showsRecent && passingCount > 0 ? 2 : 1
        size =
            switch setting("tilesize") {
            case nil: 64
            case let size as NSNumber where size.doubleValue >= Self.smallest: size.doubleValue
            default: nil
            }
    }

    /// How wide the Dock is at most, when macOS keeps `height` free for it: with an icon to spare at each side.
    func width(height: CGFloat) -> CGFloat {
        let measured = Self.measured
        // macOS makes the icons of a full Dock smaller than they are set.
        let implied = height * measured.size / measured.height
        let size = min(size ?? implied, implied)
        return (CGFloat(icons + 2) * measured.icon + CGFloat(separators) * measured.separator) * size + measured.ends
    }

    private static func bundleID(of tile: Any) -> String? {
        let data = (tile as? [String: Any])?["tile-data"] as? [String: Any]
        return data?["bundle-identifier"] as? String
    }
}
