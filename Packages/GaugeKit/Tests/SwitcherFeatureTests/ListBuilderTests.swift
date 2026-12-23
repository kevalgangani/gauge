import CoreGraphics
import Testing

@testable import SwitcherFeature

/// How the settings decide what is listed, alone and together.
struct ListBuilderTests {
    private static let finder: pid_t = 5

    /// Editor (100) with windows 1 and 2, Mail (200) with 3 which is minimized, Music (300) with
    /// none, and Finder with none; Editor is in front with window 1.
    private func desktop() -> MadeUpDesktop {
        var desktop = MadeUpDesktop(displays: 2)
        desktop.app("Editor", 100)
        desktop.app("Mail", 200)
        desktop.app("Music", 300)
        desktop.app("Finder", Self.finder, bundleID: RunningApp.finderID)
        desktop.window(1, of: 100)
        desktop.window(2, of: 100)
        desktop.window(3, of: 200, kind: .dialog) { $0.isMinimized = true }
        return desktop
    }

    private func list(
        _ slot: ShortcutSlot = .apps, _ desktop: MadeUpDesktop? = nil, front: pid_t? = 100, focused: CGWindowID? = 1,
        used: [CGWindowID] = [1, 3, 2], display: CGRect? = MadeUpDesktop.left,
        change: (inout ListOptions) -> Void = { _ in }
    ) -> [Int] {
        (desktop ?? self.desktop()).builder(front: front, focused: focused, used: used, display: display, change)
            .list(for: slot).numbers
    }

    @Test func eachShortcutHasItsOwnList() {
        #expect(list(.apps) { $0.windowlessApps = .all } == [1, 3, 2, -300, -5])
        #expect(list(.windows) { $0.windowlessApps = .all } == [1, 2])
        #expect(list(.allWindows) { $0.windowlessApps = .all } == [1, 3, 2])
    }

    @Test func appsWithoutWindows() {
        #expect(list { $0.windowlessApps = .none } == [1, 3, 2])
        #expect(list { $0.windowlessApps = .finder } == [1, 3, 2, -5])
        #expect(list { $0.windowlessApps = .all } == [1, 3, 2, -300, -5])
    }

    @Test func rulesOverrideTheChoiceForAppsWithoutWindows() {
        let music = "com.example.music"
        #expect(
            list {
                $0.windowlessApps = .none
                $0.appRules = [music: .showWithoutWindows]
            } == [1, 3, 2, -300])
        #expect(
            list {
                $0.windowlessApps = .all
                $0.appRules = [music: .windowsOnly, "com.example.mail": .windowsOnly]
            } == [1, 3, 2, -5])
    }

    @Test func neverBeatsEverything() {
        let never: (inout ListOptions) -> Void = {
            $0.windowlessApps = .all
            $0.keepsEveryAppReachable = true
            $0.appRules = ["com.example.editor": .never, "com.example.music": .never, RunningApp.finderID: .never]
        }
        #expect(list(.apps, change: never) == [3])
        #expect(list(.windows, change: never).isEmpty)
        #expect(list(.allWindows, change: never) == [3])
    }

    @Test func windowsAlwaysListsTheFrontApp() {
        #expect(list(.windows, front: 300, focused: nil) { $0.windowlessApps = .none } == [-300])
        #expect(list(.windows, front: 300, focused: nil) { $0.currentDisplayOnly = true } == [-300])
        #expect(
            list(.windows, front: 300, focused: nil) { $0.appRules = ["com.example.music": .windowsOnly] } == [-300])
        // Even when its windows are all left out; but then it isn't said to have none.
        let hidden = desktop().builder(front: 200, used: []) { $0.minimizedPlacement = .hidden }.list(for: .windows)
        #expect(hidden.numbers == [-200] && hidden.entries.first?.hasNoWindow == false)
        #expect(list(.windows, front: nil, focused: nil).isEmpty)
        #expect(list(.windows, front: 999, focused: nil).isEmpty)
    }

    @Test func minimizedWindows() {
        #expect(list { $0.minimizedPlacement = .normal } == [1, 3, 2, -5])
        #expect(list { $0.minimizedPlacement = .end } == [1, 2, -5, 3])
        #expect(list { $0.minimizedPlacement = .hidden } == [1, 2, -5])
    }

    @Test func hiddenAppsFollowTheChoiceForMinimizedOnes() {
        var desktop = MadeUpDesktop()
        desktop.app("Editor", 100)
        desktop.app("Notes", 200, isHidden: true)
        desktop.window(1, of: 100)
        desktop.window(2, of: 200)
        desktop.window(3, of: 100)
        let used: [CGWindowID] = [1, 2, 3]
        #expect(list(.apps, desktop, used: used) { $0.minimizedPlacement = .end } == [1, 3, 2])
        #expect(list(.apps, desktop, used: used) { $0.minimizedPlacement = .hidden } == [1, 3])
        for placement in MinimizedPlacement.allCases {
            let numbers = list(.apps, desktop, used: used) {
                $0.minimizedPlacement = placement
                $0.hiddenAppsLikeMinimized = false
            }
            #expect(numbers == [1, 2, 3])
        }
    }

    @Test func otherSpacesAndFullscreen() {
        var desktop = desktop()
        desktop.window(4, of: 100, space: 2)
        desktop.window(5, of: 200, frame: MadeUpDesktop.left, space: 3) { $0.isFullscreen = true }
        let used: [CGWindowID] = [1, 4, 5, 2, 3]
        #expect(list(.apps, desktop, used: used) == [1, 4, 5, 2, 3, -5])
        // A fullscreen window is listed even when other Spaces are not.
        #expect(list(.apps, desktop, used: used) { $0.currentDesktopOnly = true } == [1, 5, 2, 3, -5])
        #expect(list(.apps, desktop, used: used) { $0.showsFullscreen = false } == [1, 4, 2, 3, -5])
        #expect(
            list(.apps, desktop, used: used) {
                $0.showsFullscreen = false
                $0.currentDesktopOnly = true
            } == [1, 2, 3, -5])
    }

    @Test func onlyOneDisplay() {
        var desktop = desktop()
        desktop.window(4, of: 100, frame: CGRect(x: 1700, y: 0, width: 500, height: 500), space: 10)
        // Mostly on the left display, partly on the right one.
        desktop.window(5, of: 200, frame: CGRect(x: 1200, y: 0, width: 700, height: 500))
        let used: [CGWindowID] = [1, 4, 5]
        let onlyLeft = list(.apps, desktop, used: used, display: MadeUpDesktop.left) {
            $0.currentDisplayOnly = true
            $0.windowlessApps = .all
        }
        #expect(onlyLeft == [1, 5, 2, 3])
        let onlyRight = list(.apps, desktop, used: used, display: MadeUpDesktop.right) { $0.currentDisplayOnly = true }
        #expect(onlyRight == [4])
        #expect(
            list(.windows, desktop, used: used, display: MadeUpDesktop.right) { $0.currentDisplayOnly = true } == [4])
    }

    @Test func aWindowOnNoDisplayBelongsToTheNearest() {
        let displays = [MadeUpDesktop.left, MadeUpDesktop.right]
        func display(_ x: CGFloat) -> CGRect? {
            ListBuilder.display(holding: CGRect(x: x, y: 0, width: 10, height: 10), among: displays)
        }
        #expect(display(-500) == MadeUpDesktop.left)
        #expect(display(5000) == MadeUpDesktop.right)
        #expect(ListBuilder.display(holding: .zero, among: []) == nil)
    }

    @Test func oneEntryPerAppAffectsOnlyTheFirstShortcut() {
        var desktop = desktop()
        desktop.window(4, of: 200)
        let used: [CGWindowID] = [1, 3, 2, 4]
        // Mail's latest window is minimized, so its latest in view stands for it.
        #expect(list(.apps, desktop, used: used) { $0.oneEntryPerApp = true } == [1, 4, -5])
        #expect(list(.windows, desktop, used: used) { $0.oneEntryPerApp = true } == [1, 2])
        #expect(list(.allWindows, desktop, used: used) { $0.oneEntryPerApp = true } == [1, 3, 2, 4])
        #expect(list { $0.oneEntryPerApp = true } == [1, 3, -5])
        // The front app is there with the window in front, whatever was used last.
        #expect(list(.apps, desktop, focused: 2, used: used) { $0.oneEntryPerApp = true } == [2, 4, -5])
    }

    @Test func anOpenSwitcherKeepsTheWindowAnAppIsListedWith() {
        var desktop = desktop()
        desktop.window(4, of: 200)
        let builder = desktop.builder(front: 100, focused: 1, used: [1, 4]) { $0.oneEntryPerApp = true }
        #expect(builder.list(for: .apps).numbers == [1, 4, -5])
        #expect(builder.list(for: .apps, keeping: [.window(3)]).numbers == [1, 3, -5])
    }

    @Test func whileCommandTabIsReplacedEveryAppStaysReachable() {
        // Mail has only a minimized window, which isn't listed, and macOS's switcher is off.
        let reachable = desktop().builder(front: 100, focused: 1, used: [1, 3, 2]) {
            $0.windowlessApps = .all
            $0.keepsEveryAppReachable = true
            $0.minimizedPlacement = .hidden
        }
        let list = reachable.list(for: .apps)
        #expect(list.numbers == [1, 2, -200, -300, -5])
        #expect(list.entries.first { $0.number == -200 }?.hasNoWindow == false)
        #expect(list.entries.first { $0.number == -300 }?.hasNoWindow == true)
        // What is only on another Space stays out: that is what the setting is for.
        var elsewhere = desktop()
        elsewhere.app("Away", 400)
        elsewhere.window(9, of: 400, space: 2)
        #expect(
            self.list(.apps, elsewhere) {
                $0.windowlessApps = .all
                $0.keepsEveryAppReachable = true
                $0.currentDesktopOnly = true
            } == [1, 3, 2, -300, -5])
    }

    @Test func aBusyAppIsNeverSaidToHaveNoWindow() {
        var desktop = desktop()
        desktop.survey.reports[300] = AppReport()
        let entries = desktop.builder(front: 100) { $0.windowlessApps = .all }.list(for: .apps).entries
        #expect(entries.first { $0.number == -300 }?.hasNoWindow == false)
        #expect(entries.first { $0.number == -5 }?.hasNoWindow == true)
    }

    @Test func gaugesOwnWindowsAreListedLikeAnyOther() {
        var desktop = desktop()
        desktop.app("Gauge", 900)
        desktop.window(8, of: 900, "Settings")
        #expect(list(.apps, desktop, front: 900, focused: 8, used: [1, 3]) == [8, 1, 3, 2, -5])
    }

    @Test func theLimitKeepsTheFrontThePreviousAndEveryApp() {
        var desktop = MadeUpDesktop()
        desktop.app("Many", 100)
        desktop.app("Few", 200)
        desktop.app("Last", 300)
        let limit = ListBuilder.limit
        for id in 1...CGWindowID(limit + 20) { desktop.window(id, of: 100) }
        desktop.window(500, of: 200)
        desktop.window(501, of: 200)
        desktop.window(600, of: 300)
        let used = Array(1...CGWindowID(limit + 10)) + [501, 500, 600]
        let numbers = list(.apps, desktop, used: used)
        #expect(numbers.count == limit)
        // Dropped from the end, except what is an app's only entry; the rest keep their order.
        #expect(numbers == Array(1...(limit - 2)) + [501, 600])
    }

    @Test func moreAppsThanTheLimitAreAllListed() {
        var desktop = MadeUpDesktop()
        for pid in 1...pid_t(ListBuilder.limit + 5) { desktop.app("App \(pid)", pid) }
        #expect(list(.apps, desktop) { $0.windowlessApps = .all }.count == ListBuilder.limit + 5)
    }
}
