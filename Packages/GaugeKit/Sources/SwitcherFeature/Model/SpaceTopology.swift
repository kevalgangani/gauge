import Foundation

/// Every display's Spaces and which one it shows, from the window server's description.
struct SpaceTopology: Equatable, Sendable {
    /// One display; the only one listed when all displays share their Spaces.
    struct Display: Equatable, Sendable {
        /// The display's UUID, or "Main" when displays share their Spaces.
        let identifier: String
        /// Its Spaces from left to right, fullscreen apps' included.
        let spaces: [UInt64]
        /// The Space it shows.
        let current: UInt64?
    }

    let displays: [Display]
    /// The Spaces that hold a fullscreen app instead of a desktop.
    let fullscreen: Set<UInt64>

    /// The Spaces showing now, one for each display.
    var visible: Set<UInt64> { Set(displays.compactMap(\.current)) }

    /// How the window server marks a Space made for a fullscreen app.
    private static let fullscreenType = 4

    /// Reads `CGSCopyManagedDisplaySpaces`' answer. Nil when there is none or it names no Space,
    /// so callers can tell "no Spaces known" from a window that is on none of them. A display
    /// or Space without its identifier is skipped.
    init?(managedDisplaySpaces: [[String: Any]]?) {
        var fullscreen: Set<UInt64> = []
        let displays = (managedDisplaySpaces ?? []).compactMap { display -> Display? in
            // not a text: a key of macOS's answer.
            guard let identifier = display["Display Identifier"] as? String else { return nil }
            // not a text: a key of macOS's answer.
            let spaces = (display["Spaces"] as? [[String: Any]] ?? []).compactMap { space -> UInt64? in
                guard let id = Self.identifier(of: space) else { return nil }
                if (space["type"] as? NSNumber)?.intValue == Self.fullscreenType { fullscreen.insert(id) }
                return id
            }
            // not a text: a key of macOS's answer.
            let current = (display["Current Space"] as? [String: Any]).flatMap(Self.identifier)
            return Display(identifier: identifier, spaces: spaces, current: current)
        }
        guard displays.contains(where: { !$0.spaces.isEmpty || $0.current != nil }) else { return nil }
        self.displays = displays
        self.fullscreen = fullscreen
    }

    private static func identifier(of space: [String: Any]) -> UInt64? {
        (space["id64"] as? NSNumber)?.uint64Value
    }
}
