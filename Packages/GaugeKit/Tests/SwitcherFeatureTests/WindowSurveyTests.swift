import CoreGraphics
import Foundation
import Testing

@testable import SwitcherFeature

/// Which surfaces are windows to list: a row of the table each.
struct WindowSurveyTests {
    private let whole = MadeUpDesktop.left

    /// A desktop with one app, Editor, that has an ordinary window 1.
    private func desktop(isHidden: Bool = false) -> MadeUpDesktop {
        var desktop = MadeUpDesktop()
        desktop.app("Editor", 100, isHidden: isHidden)
        desktop.window(1, of: 100, "Letter")
        return desktop
    }

    @Test func anOrdinaryWindow() throws {
        let window = try #require(desktop().survey.windows().first)
        #expect(window.id == 1 && window.title == "Letter" && window.app.name == "Editor" && window.isInView)
    }

    @Test func aMinimizedWindowEvenWithoutAUsableSize() throws {
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .dialog, frame: .zero) { $0.isMinimized = true }
        #expect(desktop.listed == [1, 2])
        let window = try #require(desktop.survey.windows().last)
        #expect(window.isMinimized && !window.isInView)
    }

    @Test func aWindowOfAHiddenApp() throws {
        var desktop = desktop(isHidden: true)
        // Once its app is hidden, a window calls itself a dialog. This one can't be minimized.
        desktop.window(2, of: 100, kind: .dialog) { $0.hasCloseButton = true }
        #expect(desktop.listed == [1, 2])
        #expect(desktop.survey.windows().allSatisfy { !$0.isInView && !$0.isMinimized })
        let known = WindowFacts(id: 1, kind: .standard, title: "")
        let now = WindowFacts(id: 1, kind: .dialog, title: "New")
        #expect(now.keepingKind(of: known, appIsHidden: true).kind == .standard)
        #expect(now.keepingKind(of: known, appIsHidden: true).title == "New")
        #expect(now.keepingKind(of: known, appIsHidden: false).kind == .dialog)
        #expect(now.keepingKind(of: nil, appIsHidden: true).kind == .dialog)
    }

    @Test func aWindowOnAnotherSpaceThatMacOSLeavesOut() throws {
        var desktop = desktop()
        desktop.survey.reports[100]?.windows[2] = WindowFacts(
            id: 2, kind: .standard, title: "Away", frame: CGRect(x: 0, y: 0, width: 500, height: 400))
        desktop.place(2, on: [2])
        desktop.survey.reports[100]?.windows[3] = WindowFacts(
            id: 3, kind: .standard, title: "Full", frame: whole, isFullscreen: true)
        desktop.place(3, on: [3])
        let windows = desktop.survey.windows()
        #expect(windows.map(\.id) == [1, 2, 3])
        #expect(windows.map(\.isElsewhere) == [false, true, true])
        #expect(windows.map(\.isFullscreen) == [false, false, true])
    }

    @Test func aWindowOnAnotherSpaceItsAppNeverMentioned() {
        var desktop = desktop()
        desktop.surface(2, of: 100, "Away", space: 2, isOnScreen: false)
        // Without a name it is a helper of some kind, if names can be read at all.
        desktop.surface(3, of: 100, space: 2, isOnScreen: false)
        desktop.surface(4, of: 100, frame: whole, space: 3, isOnScreen: false)
        #expect(desktop.listed == [1, 2, 4])
        #expect(desktop.survey.windows().last?.isFullscreen == true)
        desktop.survey.namesAreReadable = false
        #expect(desktop.listed == [1, 2, 3, 4])
    }

    @Test func aDialogThatCanBeMinimized() {
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .dialog) { $0.canMinimize = true }
        #expect(desktop.listed == [1, 2])
    }

    @Test func noAlertSheetOrSavePanel() {
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .dialog)
        desktop.window(3, of: 100, kind: .other)
        desktop.surface(4, of: 100)
        #expect(desktop.listed == [1])
        var hidden = self.desktop(isHidden: true)
        hidden.window(2, of: 100, kind: .dialog)
        #expect(hidden.listed == [1])
    }

    @Test func noPaletteOrWindowKeptAboveOthers() {
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .floating)
        desktop.window(3, of: 100, kind: .floating, level: 3)
        desktop.window(4, of: 100, kind: .standard, level: 3)
        #expect(desktop.listed == [1])
    }

    @Test func aVideoPlayerFillingAScreen() {
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .floating, frame: whole)
        desktop.window(3, of: 100, kind: .floating, frame: whole, level: 3)
        #expect(desktop.listed == [1, 2, 3])
    }

    /// Beside a MacBook's camera the display is left free, so nothing covers all of it.
    @Test func aFullscreenWindowBelowTheCamera() {
        let below = CGRect(x: 0, y: 32, width: whole.width, height: whole.height - 32)
        var desktop = desktop()
        desktop.window(2, of: 100, kind: .floating, frame: below, level: 3) { $0.isFullscreen = true }
        desktop.window(3, of: 100, kind: .dialog, frame: below) { $0.isFullscreen = true }
        desktop.window(4, of: 100, kind: .other, frame: below) { $0.isFullscreen = true }
        desktop.window(5, of: 100, kind: .floating, frame: below, level: 3)
        #expect(desktop.listed == [1, 2, 3])
        // On a Space of its own that isn't showing, the app hasn't described it.
        desktop.surface(6, of: 100, frame: below, space: 3, isOnScreen: false)
        desktop.surface(7, of: 100, frame: below, space: 3, level: 3, isOnScreen: false)
        desktop.surface(8, of: 100, frame: below, space: 2, level: 3, isOnScreen: false)
        desktop.surface(9, of: 100, frame: below.insetBy(dx: 100, dy: 0), space: 3, isOnScreen: false)
        #expect(desktop.listed == [1, 2, 3, 6, 7])
    }

    @Test func aGameThatDrawsItsOwnFrame() {
        var desktop = MadeUpDesktop()
        desktop.app("Game", 200)
        desktop.window(1, of: 200, kind: .unknown)
        desktop.window(2, of: 200, kind: .unknown, frame: whole, level: 25)
        desktop.window(3, of: 200, kind: .unknown, level: 25)
        #expect(desktop.listed == [1, 2])
        var silent = MadeUpDesktop()
        silent.app("Synth", 300)
        silent.surface(4, of: 300)
        silent.surface(5, of: 300, frame: whole, level: 1000)
        silent.surface(6, of: 300, level: 1000)
        #expect(silent.listed == [4, 5])
        #expect(silent.survey.windows().first?.title == "Synth")
    }

    @Test func noMenuTooltipOrPopover() {
        var desktop = desktop()
        desktop.surface(2, of: 100, level: 101)
        desktop.surface(3, of: 100, frame: CGRect(x: 0, y: 0, width: 220, height: 24))
        desktop.surface(4, of: 100, frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        desktop.window(5, of: 100, kind: .unknown, frame: CGRect(x: 0, y: 0, width: 180, height: 20))
        #expect(desktop.listed == [1])
    }

    @Test func nothingTransparentInvisibleOrTiny() {
        var desktop = MadeUpDesktop()
        desktop.app("Editor", 100)
        desktop.surface(1, of: 100, opacity: 0)
        desktop.surface(2, of: 100, frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        desktop.surface(3, of: 100, frame: CGRect(x: 0, y: 0, width: 1600, height: 30))
        desktop.window(4, of: 100, frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        desktop.surface(5, of: 100, isOnScreen: false)
        #expect(desktop.listed.isEmpty)
    }

    @Test func noRemainsOfAClosedWindow() {
        var desktop = desktop()
        desktop.surface(2, of: 100, "Closed", space: nil, isOnScreen: false)
        desktop.window(3, of: 100)
        desktop.place(3, on: [])
        desktop.window(4, of: 100, frame: .zero) { $0.isMinimized = true }
        desktop.place(4, on: [])
        #expect(desktop.listed == [1])
    }

    @Test func aHelpersWindowIsItsApps() throws {
        var desktop = desktop()
        desktop.survey.owners = [101: 100]
        desktop.window(2, of: 101, "Page")
        let window = try #require(desktop.survey.windows().last)
        #expect(window.id == 2 && window.app.pid == 100 && window.process == 101)
    }

    @Test func noWindowOfAnAppWithoutADockIcon() {
        var desktop = desktop()
        desktop.surface(2, of: 999, "Agent")
        desktop.survey.reports[998] = AppReport(
            hasAnswered: true, windows: [3: WindowFacts(id: 3, kind: .standard, title: "Agent", frame: whole)])
        #expect(desktop.listed == [1])
    }

    @Test func aBusyAppHasTheWindowsMacOSShows() throws {
        var desktop = MadeUpDesktop()
        let app = desktop.app("Busy", 100)
        desktop.survey.reports[100] = nil
        #expect(!desktop.survey.hasNoWindow(app, among: []))
        desktop.surface(1, of: 100, "Shown")
        desktop.surface(2, of: 100, "In the Dock", isOnScreen: false)
        desktop.surface(3, of: 100, isOnScreen: false)
        desktop.surface(4, of: 100, frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        #expect(desktop.listed == [1, 2])
        #expect(desktop.survey.windows().map(\.isMinimized) == [false, true])
        desktop.survey.reports[100] = AppReport(hasAnswered: true)
        #expect(!desktop.survey.hasNoWindow(app, among: desktop.survey.windows()))
        #expect(desktop.survey.hasNoWindow(app, among: []))
    }

    @Test func aWindowWithoutATitleGoesByItsApp() {
        var desktop = MadeUpDesktop()
        desktop.app("Editor", 100)
        desktop.window(1, of: 100, "")
        desktop.window(2, of: 100, "  ")
        #expect(desktop.survey.windows().map(\.title) == ["Editor", "Editor"])
    }

    @Test func whenNothingSaysWhatSpacesThereAre() {
        var desktop = desktop()
        desktop.surface(2, of: 100, "Old", isOnScreen: false)
        desktop.survey.topology = nil
        desktop.survey.spaces = { _ in nil }
        #expect(desktop.survey.windows().first { $0.id == 1 }?.isInView == true)
        #expect(desktop.survey.windows().first { $0.id == 2 }?.isElsewhere == true)
    }
}

/// Reading what macOS and apps say.
struct WindowFactsTests {
    @Test func kindsComeFromRoleAndSubrole() {
        typealias Kind = WindowFacts.Kind
        #expect(Kind(role: "AXWindow", subrole: "AXStandardWindow") == .standard)
        #expect(Kind(role: "AXWindow", subrole: "AXDialog") == .dialog)
        #expect(Kind(role: "AXWindow", subrole: "AXFloatingWindow") == .floating)
        #expect(Kind(role: "AXWindow", subrole: "AXUnknown") == .unknown)
        #expect(Kind(role: "AXWindow", subrole: nil) == .unknown)
        #expect(Kind(role: "AXWindow", subrole: "AXSystemDialog") == .other)
        #expect(Kind(role: "AXSheet", subrole: nil) == .other)
    }

    @Test func surfacesAreReadFromMacOSsList() throws {
        let bounds = CGRect(x: 1, y: 2, width: 3, height: 4).dictionaryRepresentation
        var info: [CFString: Any] = [
            kCGWindowNumber: NSNumber(value: 7), kCGWindowOwnerPID: NSNumber(value: 70),
            kCGWindowLayer: NSNumber(value: 0), kCGWindowBounds: bounds, kCGWindowAlpha: NSNumber(value: 0.5),
            kCGWindowIsOnscreen: NSNumber(value: true), kCGWindowName: "A",
        ]
        let surface = try #require(SurfaceList.surface(from: info))
        #expect(surface.id == 7 && surface.pid == 70 && surface.opacity == 0.5 && surface.name == "A")
        #expect(surface.frame == CGRect(x: 1, y: 2, width: 3, height: 4) && surface.isOnScreen)
        info[kCGWindowIsOnscreen] = nil
        info[kCGWindowName] = nil
        #expect(SurfaceList.surface(from: info)?.isOnScreen == false)
        info[kCGWindowBounds] = nil
        #expect(SurfaceList.surface(from: info) == nil)
    }

    @Test func namesAreReadableWhenOtherAppsSurfacesHaveThem() {
        func surface(_ pid: pid_t, _ name: String?, level: Int = 0) -> Surface {
            Surface(id: 1, pid: pid, level: level, frame: .zero, isOnScreen: true, name: name)
        }
        #expect(SurfaceList.namesAreReadable(in: [surface(1, nil), surface(2, "")]))
        #expect(!SurfaceList.namesAreReadable(in: [surface(1, nil), surface(2, "Menubar", level: 24)]))
        #expect(!SurfaceList.namesAreReadable(in: [surface(ProcessInfo.processInfo.processIdentifier, "Settings")]))
    }
}
