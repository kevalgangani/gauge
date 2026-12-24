import AppKit
import Testing

@testable import Gauge

/// Pins how high the Settings window is for a module's Dropdown tab, and where it goes.
@Suite struct SettingsWindowHeightTests {
    private var rule = SettingsWindowHeight()

    /// The window's height after `page` is shown in it, `now` being its height before.
    private mutating func fit(_ id: String?, _ needed: CGFloat = 0, now: CGFloat, limit: CGFloat = 1400) -> CGFloat {
        rule.height(
            for: id.map { SettingsWindowHeight.Page(id: .init(rawValue: $0), height: needed) }, now: now, limit: limit)
    }

    @Test mutating func aShortPageLeavesTheWindowAlone() {
        #expect(fit("disk", 500, now: 640) == 640)
        #expect(fit(nil, now: 640) == 640)
    }

    @Test mutating func aLongPageGetsWhatItNeedsAndGivesItBack() {
        #expect(fit("cpu", 900.4, now: 640) == 901)
        #expect(fit(nil, now: 901) == 640)
    }

    @Test mutating func theScreenIsTheLimit() {
        #expect(fit("cpu", 1500, now: 640, limit: 980) == 980)
        #expect(fit(nil, now: 980, limit: 980) == 640)
        // One the user made higher than that stays.
        #expect(fit("cpu", 1500, now: 1000, limit: 980) == 1000)
    }

    @Test mutating func aHeightSetByHandBeforeIsTheLeast() {
        #expect(fit("disk", 700, now: 1000) == 1000)
        #expect(fit("cpu", 1100, now: 1000) == 1100)
        #expect(fit(nil, now: 1100) == 1000)
    }

    @Test(arguments: [700, 1200] as [CGFloat])
    mutating func aHeightSetByHandMeanwhileStays(byHand: CGFloat) {
        #expect(fit("cpu", 900, now: 640) == 900)
        // Nothing the page does with less room than it had takes the window back.
        #expect(fit("cpu", 850, now: byHand) == byHand)
        #expect(fit("cpu", 900, now: byHand) == byHand)
        #expect(fit(nil, now: byHand) == byHand)
    }

    @Test mutating func whatTheUserDidLastCounts() {
        #expect(fit("cpu", 752, now: 640) == 752)
        #expect(fit("cpu", 752, now: 850) == 850)
        // Back to the very height that the page had asked for.
        #expect(fit("cpu", 752, now: 752) == 752)
        #expect(fit(nil, now: 752) == 752)
    }

    /// macOS makes a window lower itself when its display goes, or gets a smaller resolution.
    @Test(arguments: [700, 900] as [CGFloat])
    mutating func onASmallerScreenItIsFittedAgain(madeLowerTo now: CGFloat) {
        #expect(fit("cpu", 900, now: 640) == 900)
        #expect(fit("cpu", 900, now: now, limit: 700) == 700)
        #expect(fit("cpu", 900, now: 700, limit: 1400) == 900)
        #expect(fit(nil, now: 900) == 640)
    }

    @Test mutating func onASmallerScreenTheUsersOwnHeightIsKeptForLater() {
        #expect(fit("cpu", 1100, now: 1000) == 1100)
        #expect(fit("cpu", 1100, now: 800, limit: 800) == 800)
        #expect(fit("cpu", 1100, now: 800, limit: 1400) == 1100)
        #expect(fit(nil, now: 1100) == 1000)
    }

    /// Moving or closing the window there asks again, and is no wish for another height.
    @Test mutating func whatIsKeptForLaterOutlivesTheNextMove() {
        #expect(fit("cpu", 1100, now: 1000) == 1100)
        #expect(fit("cpu", 1100, now: 800, limit: 800) == 800)
        #expect(fit(nil, now: 800, limit: 800) == 800)
        #expect(fit(nil, now: 800, limit: 800) == 800)
        #expect(!rule.isUsersOwn)
        #expect(fit("cpu", 1100, now: 800, limit: 1400) == 1100)
        #expect(fit(nil, now: 1100) == 1000)
        #expect(rule.isUsersOwn)
    }

    /// What the user makes of it on the smaller screen is their wish again.
    @Test mutating func aHeightSetByHandOnTheSmallerScreenStays() {
        #expect(fit("cpu", 900, now: 640) == 900)
        #expect(fit("cpu", 900, now: 700, limit: 700) == 700)
        #expect(fit("cpu", 900, now: 660, limit: 700) == 660)
        #expect(fit("cpu", 900, now: 660, limit: 1400) == 660)
        #expect(fit(nil, now: 660) == 660)
    }

    /// Without a long page nothing is done about screens: macOS sees to that.
    @Test mutating func withoutALongPageNothingIsFitted() {
        #expect(fit(nil, now: 1000) == 1000)
        #expect(fit(nil, now: 700, limit: 700) == 700)
        #expect(fit(nil, now: 700, limit: 1400) == 700)
    }

    /// The window doesn't jump when a section goes, or when a list of processes gets shorter.
    @Test mutating func whileThePageIsOpenTheWindowOnlyGrows() {
        #expect(fit("cpu", 900, now: 640) == 900)
        #expect(fit("cpu", 800, now: 900) == 900)
        #expect(fit("cpu", 880, now: 900) == 900)
        #expect(fit("cpu", 950, now: 900) == 950)
        #expect(fit(nil, now: 950) == 640)
    }

    /// A page that has just come can take back a height that it gave too early, unless the user has
    /// made the window another one.
    @Test mutating func aPageThatIsStillSettlingCanNeedLess() {
        let settling = { SettingsWindowHeight.Page(id: "cpu", height: $0, isSettling: true) }
        #expect(rule.height(for: settling(760), now: 640, limit: 1400) == 760)
        #expect(rule.height(for: settling(752), now: 760, limit: 1400) == 752)
        #expect(fit("cpu", 700, now: 752) == 752)
        #expect(rule.height(for: settling(690), now: 800, limit: 1400) == 800)
        #expect(fit(nil, now: 800) == 800)
    }

    @Test mutating func anotherModulesPageGetsItsOwnHeightAtOnce() {
        #expect(fit("cpu", 900, now: 640) == 900)
        #expect(fit("disk", 700, now: 900) == 700)
        #expect(fit("sound", 500, now: 700) == 640)
    }

    // MARK: - Where it goes

    /// Free from y 80 to 980.
    private static let screen = CGRect(x: 0, y: 80, width: 1500, height: 900)

    /// The window's frame after `page` is shown in it.
    private mutating func place(_ id: String?, _ needed: CGFloat = 0, from window: CGRect) -> CGRect {
        let height = fit(id, needed, now: window.height, limit: Self.screen.height)
        return rule.frame(of: window, height: height, on: Self.screen)
    }

    @Test mutating func lowOnTheScreenItComesBackWhereItWas() {
        let window = CGRect(x: 100, y: 120, width: 900, height: 640)
        let grown = place("cpu", 800, from: window)
        #expect(grown == CGRect(x: 100, y: 80, width: 900, height: 800))
        // By way of another page that needs less.
        let other = place("disk", 700, from: grown)
        #expect(other == CGRect(x: 100, y: 80, width: 900, height: 700))
        #expect(place(nil, from: other) == window)
    }

    @Test mutating func movedMeanwhileItStaysWhereTheUserPutIt() {
        let grown = place("cpu", 800, from: CGRect(x: 100, y: 120, width: 900, height: 640))
        let moved = grown.offsetBy(dx: 30, dy: 50)
        #expect(place("cpu", 800, from: moved) == moved)
        #expect(place(nil, from: moved) == CGRect(x: 130, y: 290, width: 900, height: 640))
    }

    /// As the user had it, also when it hung over the end of the screen.
    @Test mutating func aWindowThatHungOverTheEndDoesSoAgain() {
        let window = CGRect(x: 100, y: 20, width: 900, height: 640)
        let grown = place("cpu", 800, from: window)
        #expect(grown == CGRect(x: 100, y: 80, width: 900, height: 800))
        #expect(place(nil, from: grown) == window)
    }

    @Test func theTitleBarStaysAndTheWindowGoesUpOnlyAtTheEndOfTheScreen() {
        let window = CGRect(x: 100, y: 300, width: 900, height: 640)
        let frame = { (window: CGRect, height: CGFloat) in
            var rule = SettingsWindowHeight()
            return rule.frame(of: window, height: height, on: Self.screen)
        }
        #expect(frame(window, 800) == CGRect(x: 100, y: 140, width: 900, height: 800))
        #expect(frame(window, 880) == CGRect(x: 100, y: 80, width: 900, height: 880))
        #expect(frame(window, 500) == CGRect(x: 100, y: 440, width: 900, height: 500))
        // Getting lower, a window that hangs over the end of the screen isn't moved.
        let low = CGRect(x: 100, y: -200, width: 900, height: 640)
        #expect(frame(low, 600) == CGRect(x: 100, y: -160, width: 900, height: 600))
    }
}
