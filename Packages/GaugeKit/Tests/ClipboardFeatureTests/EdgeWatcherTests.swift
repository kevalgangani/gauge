import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins when the pointer at the edge of the screen opens the history, and when it is watched.
@MainActor
@Suite(.survivesRunLoopStops) struct EdgeWatcherTests {
    typealias Harness = EdgeHarness

    @Test func restingThreeTenthsOfASecondOpensIt() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.29)
            #expect(harness.panel.openings == 0)
            await harness.pass(0.01)
            #expect(harness.panel.openings == 1)
        }
    }

    @Test func passingByDoesNot() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.2)
            await harness.move(700, 40)
            await harness.pass(0.2)
            #expect(harness.panel.openings == 0)
            // The time there before doesn't count.
            await harness.move(700, 0)
            await harness.pass(0.2)
            #expect(harness.panel.openings == 0)
            await harness.pass(0.1)
            #expect(harness.panel.openings == 1)
        }
    }

    /// On the way to something else at the edge. Where it ends, it rests.
    @Test func movingAlongTheEdgeIsntResting() async {
        await Harness.run { harness in
            for step in 0..<10 {
                await harness.move(200 + CGFloat(step) * 40, 0)
                await harness.pass(0.1)
            }
            #expect(harness.panel.openings == 0)
            await harness.pass(0.2)
            #expect(harness.panel.openings == 1)
        }
    }

    /// A hand that holds the pointer against the edge is never quite still.
    @Test func tremblingIsResting() async {
        await Harness.run { harness in
            for x in [700, 704, 698, 701] {
                await harness.move(CGFloat(x), 0)
                await harness.pass(0.08)
            }
            #expect(harness.panel.openings == 1)
        }
    }

    @Test func overTheDockItDoesNot() async {
        await Harness.run { harness in
            let frame = Harness.screen.frame
            let visible = CGRect(x: 0, y: 80, width: 1440, height: 790)
            harness.screens = [EdgeDesktop.Screen(frame: frame, visible: visible)]
            harness.center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            await harness.move(700, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 0)
            await harness.move(50, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    @Test func withAHiddenDockAtTheBottomItIsOff() async {
        await Harness.run { harness in
            #expect(harness.isWatched && harness.watcher.isPossible)
            harness.changeDock(EdgeDesktop.Dock(autohides: true, isAtBottom: true))
            #expect(!harness.isWatched && !harness.watcher.isPossible)
            harness.changeDock(EdgeDesktop.Dock(autohides: true, isAtBottom: false))
            #expect(harness.isWatched && harness.watcher.isPossible)
        }
    }

    /// The row in Settings says why it is off before it was ever on.
    @Test func whetherItIsPossibleIsKnownWhileItIsOff() async {
        await Harness.run(isOn: false) { harness in
            harness.changeDock(EdgeDesktop.Dock(autohides: true))
            #expect(!harness.watcher.isPossible)
            harness.changeDock(EdgeDesktop.Dock())
            #expect(harness.watcher.isPossible && !harness.isWatched)
        }
    }

    /// Nobody told of the Dock, but it is asked again before the panel opens.
    @Test func aDockThatHidUnnoticedKeepsItClosed() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.dock = EdgeDesktop.Dock(autohides: true)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            #expect(!harness.isWatched && !harness.watcher.isPossible)
        }
    }

    /// Something is dragged to the edge.
    @Test func heldButtonsDoNot() async {
        await Harness.run { harness in
            harness.isButtonHeld = true
            await harness.move(700, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 0)
            // Letting go isn't resting yet.
            await harness.move(600, 0)
            harness.isButtonHeld = false
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            await harness.move(601, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    @Test func aButtonPressedWhileItRestsKeepsItClosed() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.isButtonHeld = true
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
        }
    }

    @Test func nothingIsWatchedWhileOff() async {
        await Harness.run(isOn: false) { harness in
            #expect(!harness.isWatched)
            harness.settings.opensAtEdge = true
            await harness.settle()
            #expect(!harness.isWatched)
            harness.settings.isEnabled = true
            harness.watcher.apply()
            #expect(harness.isWatched)
            harness.settings.isEnabled = false
            harness.watcher.apply()
            #expect(!harness.isWatched)
        }
    }

    @Test func itFollowsItsSetting() async {
        await Harness.run { harness in
            for isOn in [false, true, false, true] {
                harness.settings.opensAtEdge = isOn
                await harness.settle()
                #expect(harness.isWatched == isOn)
            }
            #expect(harness.startings == 3)
        }
    }

    @Test func turnedOffWhileThePointerRestsItStaysClosed() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.settings.isEnabled = false
            harness.watcher.apply()
            // Turned on again at once, nothing of before counts.
            harness.settings.isEnabled = true
            harness.watcher.apply()
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
        }
    }

    @Test func applyingAgainAddsNoMonitors() async {
        await Harness.run { harness in
            harness.watcher.apply()
            harness.center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            #expect(harness.startings == 1)
        }
    }

    @Test func afterClosingThePointerHasToLeaveFirst() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
            harness.panel.isOpen = false
            await harness.settle()
            await harness.move(720, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 1)
            await harness.move(720, 20)
            await harness.move(720, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 2)
        }
    }

    /// Nothing told that it left, such as over a window of Gauge. Coming back, it opens.
    @Test func closedWithThePointerElsewhereItOpensAgain() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.3)
            await harness.settle()
            harness.moveUnseen(700, 300)
            harness.panel.isOpen = false
            await harness.settle()
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 2)
        }
    }

    /// The pointer lies at the edge, unseen since a drag, while the shortcut opens and closes the panel.
    @Test func afterTheShortcutThePointerHasToLeaveToo() async {
        await Harness.run { harness in
            harness.isButtonHeld = true
            await harness.move(700, 0)
            harness.isButtonHeld = false
            harness.panel.isOpen = true
            await harness.settle()
            harness.panel.isOpen = false
            await harness.settle()
            await harness.move(701, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 0)
        }
    }

    @Test func anOpenPanelStaysAsItIs() async {
        await Harness.run { harness in
            harness.panel.isOpen = true
            await harness.settle()
            await harness.move(700, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 0 && harness.panel.isOpen)
            // It waits once, not again and again.
            await harness.move(701, 0)
            #expect(harness.waits == 0)
            harness.panel.isOpen = false
            await harness.settle()
            await harness.pass(1)
            #expect(harness.panel.openings == 0)
        }
    }

    @Test func elsewhereNothingWaits() async {
        await Harness.run { harness in
            for y in [2, 300, 899] { await harness.move(700, CGFloat(y)) }
            #expect(harness.waits == 0)
            // Along the edge there is one wait, not one for each movement.
            for x in [100, 200, 300] { await harness.move(CGFloat(x), 0) }
            #expect(harness.waits == 1)
        }
    }

    /// A hot corner can lock the Mac, and the history mustn't open behind the lock screen.
    @Test(arguments: [5, 1435]) func theCornersDoNot(x: CGFloat) async {
        await Harness.run { harness in
            await harness.move(x, 0)
            await harness.pass(1)
            #expect(harness.panel.openings == 0)
        }
    }
}
