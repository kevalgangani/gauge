/// Where a window is, seen from the Spaces showing now.
enum SpacePlace: Equatable, Sendable {
    /// Its Space is showing.
    case showing
    /// Its Space is this many to the right, or to the left when negative.
    case away(Int)
    /// It has gone, or the window server can't say.
    case unknown
}

// MARK: - Finding a window's Space

extension SpaceTopology {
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
