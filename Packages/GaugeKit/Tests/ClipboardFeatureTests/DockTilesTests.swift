import CoreGraphics
import Testing

@testable import ClipboardFeature

/// Pins how wide the Dock is taken to be, by what its settings say stands in it.
@Suite struct DockTilesTests {
    /// A Dock with Finder, Trash, `kept` apps and one folder.
    private func settings(kept: [String], recent: [String] = [], size: Any? = 98.0) -> [String: Any] {
        var settings: [String: Any] = [
            "persistent-apps": kept.map(tile), "persistent-others": [["tile-type": "directory-tile"]],
            "recent-apps": recent.map(tile),
        ]
        settings["tilesize"] = size
        return settings
    }

    private func tile(_ id: String) -> [String: Any] {
        ["tile-type": "file-tile", "tile-data": ["bundle-identifier": id]]
    }

    private func width(_ settings: [String: Any], running: [String?] = [], height: CGFloat = 124) -> CGFloat? {
        DockTiles(setting: { settings[$0] }, running: running)?.width(height: height)
    }

    /// The width of so many icons and separators of 98 pt, with an icon to spare at each side.
    private func icons(_ count: CGFloat, separators: CGFloat = 1, size: CGFloat = 98) -> CGFloat {
        (count + 2) * 1.04 * size + separators * 0.47 * size + 16
    }

    private func isNear(_ width: CGFloat?, _ other: CGFloat) -> Bool { width.map { abs($0 - other) < 0.01 } ?? false }

    /// Measured on a Mac: 1026 pt, with one app kept and five others running or used last.
    @Test func itIsAsWideAsARealOne() throws {
        let settings = settings(kept: ["a"], recent: ["b", "c", "d"])
        let width = try #require(width(settings, running: ["com.apple.finder", "a", "b", "e", "f"]))
        let spare = 2 * 1.04 * 98.0
        #expect(abs(width - spare - 1026) < 2)
        let frame = CGRect(x: 0, y: 0, width: 2056, height: 1329)
        let screen = EdgeDesktop.Screen(frame: frame, visible: CGRect(x: 0, y: 124, width: 2056, height: 1166))
        let tiles = DockTiles(setting: { settings[$0] }, running: ["com.apple.finder", "a", "b", "e", "f"])
        let area = try #require(EdgeRule.dockArea(on: screen, tiles: tiles))
        #expect(abs(area.width - width) < 0.01 && abs(area.midX - 1028) < 0.01)
        #expect(area.minY == 0 && area.height == 124)
    }

    /// Finder is always there, and an app that is kept, runs and was used last is there once.
    @Test func nothingCountsTwice() {
        let settings = settings(kept: ["a", "b"], recent: ["b", "c"])
        #expect(isNear(width(settings, running: ["com.apple.finder", "a", "c", "c"]), icons(6, separators: 2)))
    }

    /// An app without a bundle id can't be the same as another one.
    @Test func appsWithoutAnIDCountEach() {
        #expect(isNear(width(settings(kept: []), running: [nil, nil]), icons(5, separators: 2)))
    }

    /// Without them, running apps stand with those that are kept.
    @Test func recentAppsCountOnlyWhenTheyAreShown() {
        var settings = settings(kept: ["a"], recent: ["b", "c"])
        settings["show-recents"] = false
        #expect(isNear(width(settings, running: ["d"]), icons(5)))
        settings["show-recents"] = true
        #expect(isNear(width(settings, running: ["d"]), icons(7, separators: 2)))
    }

    @Test func spacersCount() {
        var settings = settings(kept: ["a"])
        settings["persistent-apps"] = [tile("a"), ["tile-type": "spacer-tile"], ["tile-type": "small-spacer-tile"]]
        #expect(isNear(width(settings), icons(6)))
    }

    /// macOS makes the icons of a full Dock smaller than they are set.
    @Test func itsHeightSaysHowSmallTheIconsAre() {
        #expect(isNear(width(settings(kept: ["a"]), height: 62), icons(4, size: 49)))
        // A small one can't be higher than it is set.
        #expect(isNear(width(settings(kept: ["a"], size: 32), height: 62), icons(4, size: 32)))
    }

    @Test func aFullDockLeavesNoEdge() {
        let settings = settings(kept: (0..<40).map(String.init))
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screen = EdgeDesktop.Screen(frame: frame, visible: CGRect(x: 0, y: 50, width: 1440, height: 820))
        let area = EdgeRule.dockArea(on: screen, tiles: DockTiles(setting: { settings[$0] }, running: []))
        #expect(area == CGRect(x: 0, y: 0, width: 1440, height: 50))
    }

    @Test func aFewIconsLeaveMostOfAWideScreen() throws {
        let settings = settings(kept: [], size: 48)
        let frame = CGRect(x: -3440, y: 0, width: 3440, height: 1440)
        let screen = EdgeDesktop.Screen(frame: frame, visible: CGRect(x: -3440, y: 61, width: 3440, height: 1349))
        let area = try #require(
            EdgeRule.dockArea(on: screen, tiles: DockTiles(setting: { settings[$0] }, running: [])))
        #expect(area.width < 300 && abs(area.midX + 1720) < 0.01)
    }

    @Test(arguments: ["persistent-apps", "persistent-others"])
    func withoutWhatIsKeptThereItCantBeTold(key: String) {
        var settings = settings(kept: ["a"])
        settings[key] = "a"
        #expect(width(settings) == nil)
        settings[key] = nil
        #expect(width(settings) == nil)
    }

    /// None were used, or macOS saves them in another way.
    @Test func withoutRecentAppsOnlyRunningOnesCount() {
        var settings = settings(kept: ["a"])
        settings["recent-apps"] = nil
        #expect(isNear(width(settings, running: ["b"]), icons(5, separators: 2)))
        settings["recent-apps"] = 3
        #expect(width(settings, running: ["b"]) == nil)
    }

    /// Recent apps are shown unless the user turned them off.
    @Test func anUnclearSwitchCountsAsOn() {
        var settings = settings(kept: ["a"], recent: ["b"])
        settings["show-recents"] = "maybe"
        #expect(isNear(width(settings), icons(5, separators: 2)))
    }

    /// Without a size it is macOS's own. One that can't be read is as its height implies.
    @Test func withoutASizeItsHeightAndTheUsualOneTell() {
        #expect(isNear(width(settings(kept: ["a"], size: nil)), icons(4, size: 64)))
        #expect(isNear(width(settings(kept: ["a"], size: "large")), icons(4, size: 98)))
        #expect(isNear(width(settings(kept: ["a"], size: -5)), icons(4, size: 98)))
    }

    /// macOS makes no icon smaller than 16 pt, so a smaller one says nothing, and the Dock would be taken for narrow.
    @Test func aSizeThatNoDockHasIsNotBelieved() {
        #expect(isNear(width(settings(kept: ["a"], size: 15.9)), icons(4, size: 98)))
        #expect(isNear(width(settings(kept: ["a"], size: 16)), icons(4, size: 16)))
    }

    /// A tile of another form is still a tile.
    @Test func tilesOfAnotherFormCountToo() {
        var settings = settings(kept: [])
        settings["persistent-apps"] = ["a", ["tile-data": 5]] as [Any]
        #expect(isNear(width(settings), icons(5)))
    }
}
