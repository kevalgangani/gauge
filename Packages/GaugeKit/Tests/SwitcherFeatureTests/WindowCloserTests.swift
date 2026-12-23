import CoreGraphics
import Testing

@testable import SwitcherFeature

@MainActor
struct WindowCloserTests {
    private let desk = FakeWindowDesk()
    private let closer: WindowCloser
    private final class Notes { var all: [String] = [] }
    private let notes = Notes()

    init() {
        closer = WindowCloser(desk: desk)
        closer.onBegin = { [notes] in notes.all.append("begin \($0.count)") }
        closer.onGone = { [notes] in notes.all.append("gone") }
        closer.onStay = { [notes] in notes.all.append("stay \($0.count)") }
    }

    private let app = RunningApp(pid: 1, bundleID: "a", name: "A", isHidden: false)
    private func entry(_ id: CGWindowID, isFullscreen: Bool = false) -> SwitcherEntry {
        var window = ListedWindow(id: id, app: app, process: 1, title: "Window")
        window.isFullscreen = isFullscreen
        return SwitcherEntry(window: window)
    }

    @Test func aWindowIsClosedOnlyOnceItHasGone() async {
        desk.events = [(.milliseconds(450), { $0.open.remove(10) })]
        let task = closer.close(entry(10))
        #expect(notes.all == ["begin 1"])
        await task?.value
        #expect(notes.all == ["begin 1", "gone"] && desk.done == ["close 10"])
        #expect(desk.now - desk.start >= .milliseconds(400))
    }

    @Test func aFullscreenWindowLeavesFullscreenFirst() async {
        desk.open = []
        await closer.close(entry(10, isFullscreen: true))?.value
        #expect(desk.done == ["leave fullscreen", "close 10"])
    }

    @Test func oneThatAsksToSaveIsStaying() async {
        desk.events = [(.milliseconds(250), { $0.surfaces.insert(99) })]
        await closer.close(entry(10))?.value
        #expect(notes.all == ["begin 1", "stay 1"] && desk.now - desk.start < .seconds(1))
        #expect(!desk.done.contains("beep"))
    }

    @Test func oneThatDoesNothingIsStayingAfterAWhile() async {
        await closer.close(entry(10))?.value
        #expect(notes.all == ["begin 1", "stay 1"] && desk.now - desk.start == .seconds(2))
    }

    @Test func whatCannotBeDoneBeeps() async {
        #expect(closer.close(SwitcherEntry(app: app, hasNoWindow: true)) == nil)
        #expect(desk.done == ["beep"] && notes.all.isEmpty)
        desk.closeWorks = false
        await closer.close(entry(10))?.value
        #expect(desk.done == ["beep", "close 10", "beep"] && notes.all == ["begin 1", "stay 1"])
    }

    @Test func finderAndGaugeAreNotQuit() {
        for (pid, bundleID) in [(1, RunningApp.finderID), (OwnWindows.pid, "gauge")] {
            desk.done = []
            let app = RunningApp(pid: pid, bundleID: bundleID, name: "", isHidden: false)
            #expect(closer.quit(SwitcherEntry(app: app, hasNoWindow: true), all: []) == nil)
            #expect(desk.done == ["beep"] && notes.all.isEmpty)
        }
    }

    @Test func anAppMayTakeSecondsToQuit() async {
        desk.events = [
            (.seconds(2), { $0.surfaces.insert(99) }), (.milliseconds(2500), { $0.surfaces.remove(99) }),
            (.seconds(9), { $0.running.remove(1) }),
        ]
        await closer.quit(entry(10), all: [.window(10), .window(11)])?.value
        #expect(notes.all == ["begin 2", "gone"] && desk.done == ["quit 1"])
    }

    @Test func anAppThatAsksSomethingIsStaying() async {
        desk.events = [(.seconds(1), { $0.surfaces.insert(99) })]
        await closer.quit(entry(10), all: [.window(10), .window(11)])?.value
        #expect(notes.all == ["begin 2", "stay 2"] && desk.now - desk.start < .seconds(3))
    }
}
