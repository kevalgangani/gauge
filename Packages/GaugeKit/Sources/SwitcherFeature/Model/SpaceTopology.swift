import CoreGraphics
import Foundation

/// The Spaces of every display: which ones show now and which are fullscreen apps.
struct SpaceTopology: Equatable, Sendable {
    /// One display's Spaces, left to right.
    struct Display: Equatable, Sendable {
        let identifier: String
        let spaces: [UInt64]
        let current: UInt64?
    }

    let displays: [Display]
    /// The Spaces showing now, one per display.
    let visible: Set<UInt64>
    /// The Spaces that hold a fullscreen app.
    let fullscreen: Set<UInt64>

    /// The window server's fullscreen Space type.
    private static let fullscreenType = 4

    /// Reads the window server's description of each display's Spaces; nil when it is missing.
    init?(managedDisplaySpaces list: [[String: Any]]?) {
        guard let list, !list.isEmpty else { return nil }
        var displays: [Display] = []
        var visible: Set<UInt64> = []
        var fullscreen: Set<UInt64> = []
        for entry in list {
            let spaces = (entry["Spaces"] as? [[String: Any]]) ?? []
            var ids: [UInt64] = []
            for space in spaces {
                guard let id = Self.id(space) else { continue }
                ids.append(id)
                if (space["type"] as? NSNumber)?.intValue == Self.fullscreenType { fullscreen.insert(id) }
            }
            let current = (entry["Current Space"] as? [String: Any]).flatMap(Self.id)
            if let current { visible.insert(current) }
            let identifier = entry["Display Identifier"] as? String ?? ""
            displays.append(Display(identifier: identifier, spaces: ids, current: current))
        }
        self.displays = displays
        self.visible = visible
        self.fullscreen = fullscreen
    }

    private static func id(_ space: [String: Any]) -> UInt64? {
        (space["id64"] as? NSNumber)?.uint64Value ?? (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
    }

    /// Whether a window on `spaces` is parked on a Space that isn't showing. A window on no
    /// Space at all is a leftover surface, not a parked one.
    func isOnHiddenSpace(_ spaces: [UInt64]) -> Bool {
        !spaces.isEmpty && !visible.isEmpty && visible.isDisjoint(with: spaces)
    }

    /// Whether a window on `spaces` is on a fullscreen app's Space.
    func isOnFullscreenSpace(_ spaces: [UInt64]) -> Bool {
        !fullscreen.isDisjoint(with: spaces)
    }

    /// How far `space` is from the one its display shows: 2 is two Spaces to the right, -1 the
    /// one on the left. Nil when it is showing, or on no display.
    func steps(to space: UInt64) -> Int? {
        guard let display = display(holding: space), let current = display.current,
            let here = display.spaces.firstIndex(of: current), let there = display.spaces.firstIndex(of: space),
            here != there
        else { return nil }
        return there - here
    }

    /// Where a window on `spaces` is; the nearest of them when it is on several.
    func place(of spaces: [UInt64]) -> SpacePlace {
        if !visible.isDisjoint(with: spaces) { return .showing }
        return spaces.compactMap(steps).min { abs($0) < abs($1) }.map(SpacePlace.away) ?? .unknown
    }

    /// Whether macOS's shortcuts to move a Space over work on the display with a window on
    /// `spaces`. When each display has its own Spaces, they are taken to move those of the display
    /// the pointer is on, `pointerDisplay`. Apple doesn't document this; if a press moves another
    /// display after all, it gets no nearer and ``SpaceTraveller`` stops.
    func shortcutsReach(_ spaces: [UInt64], pointerDisplay: String?) -> Bool {
        displays.count == 1 || spaces.contains { display(holding: $0)?.identifier == pointerDisplay }
    }

    private func display(holding space: UInt64) -> Display? {
        displays.first { $0.spaces.contains(space) }
    }
}

/// Where a window is, seen from the Spaces showing now.
enum SpacePlace: Equatable, Sendable {
    /// Its Space is showing.
    case showing
    /// Its Space is this many to the right, or to the left when negative.
    case away(Int)
    /// It has gone, or the window server can't say.
    case unknown
}
