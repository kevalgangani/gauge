import CoreGraphics
import Foundation

/// Reads macOS's own list of surfaces and displays. It asks only the window server, never an
/// app, so it answers in a few milliseconds however busy apps are.
enum SurfaceList {
    /// Every surface, front to back; those off screen are among them. The desktop's icons and
    /// picture are left out.
    static func everything() -> [Surface] {
        read([.optionAll, .excludeDesktopElements])
    }

    /// Only what is on screen, which takes a quarter of the time.
    static func onScreen() -> [Surface] {
        read([.optionOnScreenOnly, .excludeDesktopElements])
    }

    /// The displays, with the origin at the top left of the first one, as surfaces' frames have it.
    static func displays() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).map(CGDisplayBounds)
    }

    /// Whether `surfaces` came with names, which takes Screen Recording permission: with it, each
    /// has one, if only an empty one; without it, other apps' windows have none. Asking macOS
    /// about the permission itself takes longer than everything else about opening the switcher.
    static func namesAreReadable(in surfaces: [Surface]) -> Bool {
        surfaces.contains { $0.name != nil && $0.level == 0 && $0.pid != ProcessInfo.processInfo.processIdentifier }
    }

    private static func read(_ options: CGWindowListOption) -> [Surface] {
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap(surface)
    }

    /// One entry of the list; nil without the fields every surface has.
    static func surface(from info: [CFString: Any]) -> Surface? {
        guard let id = info[kCGWindowNumber] as? CGWindowID, let pid = info[kCGWindowOwnerPID] as? pid_t,
            let level = info[kCGWindowLayer] as? Int, let bounds = info[kCGWindowBounds] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return Surface(
            id: id, pid: pid, level: level, frame: frame, opacity: info[kCGWindowAlpha] as? Double ?? 1,
            isOnScreen: info[kCGWindowIsOnscreen] as? Bool ?? false, name: info[kCGWindowName] as? String)
    }
}
