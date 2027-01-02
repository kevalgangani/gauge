import AppKit
import Testing

@testable import ClipboardFeature

/// What happens while the pointer rests, and keeps the history closed.
extension EdgeWatcherTests {
    /// What stands there is read when the pointer comes to the edge and before the panel opens, not as it moves.
    @Test func whatStandsInTheDockIsReadOnlyAtTheEdge() async {
        await Harness.run { harness in
            let visible = CGRect(x: 0, y: 80, width: 1440, height: 790)
            harness.screens = [EdgeDesktop.Screen(frame: Harness.screen.frame, visible: visible)]
            harness.watcher.apply()
            await harness.move(50, 300)
            await harness.move(50, 2)
            #expect(harness.tileReadings == 0)
            for x in [700, 300, 100, 60, 40] { await harness.move(CGFloat(x), 0) }
            #expect(harness.tileReadings == 1)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
            #expect(harness.tileReadings == 2)
        }
    }

    /// An app that opened meanwhile made the Dock wider.
    @Test func aDockThatGrewOverThePointerKeepsItClosed() async {
        await Harness.run { harness in
            func tiles(_ count: Int) -> DockTiles? {
                let settings: [String: Any] = [
                    "persistent-apps": [Any](repeating: "app", count: count), "persistent-others": [Any](),
                ]
                return DockTiles(setting: { settings[$0] }, running: [])
            }
            let visible = CGRect(x: 0, y: 80, width: 1440, height: 790)
            harness.screens = [EdgeDesktop.Screen(frame: Harness.screen.frame, visible: visible)]
            harness.tiles = tiles(2)
            harness.watcher.apply()
            await harness.move(200, 0)
            harness.tiles = tiles(30)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            harness.tiles = tiles(2)
            await harness.move(200, 50)
            await harness.move(200, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// The button is up again when the time is over.
    @Test func aClickWhileItRestsKeepsItClosed() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.1)
            harness.isButtonHeld = true
            harness.isButtonHeld = false
            await harness.pass(0.2)
            #expect(harness.panel.openings == 0)
            await harness.move(701, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// On a busy Mac the wait ends late.
    @Test func aClickLongBeforeALateEndCountsToo() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            await harness.pass(0.1)
            harness.isButtonHeld = true
            harness.isButtonHeld = false
            await harness.pass(0.9)
            #expect(harness.panel.openings == 0)
        }
    }

    /// Nothing tells of the way the pointer goes in a drag.
    @Test func aPointerThatWentElsewhereUnseenKeepsItClosed() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.moveUnseen(711, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
        }
    }

    private nonisolated static let sleeps = [
        (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
        (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
        (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification),
    ]

    @Test(arguments: sleeps)
    func asleepNothingOpensUntilItWakes(_ sleep: Notification.Name, _ wake: Notification.Name) async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.workspace.post(name: sleep, object: nil)
            await harness.pass(0.3)
            await harness.move(600, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            harness.workspace.post(name: wake, object: nil)
            await harness.move(500, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// The Mac wakes before it is unlocked.
    @Test func lockedNothingOpensUntilItIsUnlocked() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            harness.workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            await harness.pass(0.3)
            harness.workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            await harness.move(600, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            harness.locks.post(name: PanelDesktop.unlocked, object: nil)
            await harness.move(500, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// Nobody told that the screens are on again, but someone unlocked the Mac.
    @Test func unlockingEndsEverySleep() async {
        await Harness.run { harness in
            harness.workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            harness.locks.post(name: PanelDesktop.unlocked, object: nil)
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// The notice that it was unlocked can be lost. What macOS says of the session is a second sign.
    @Test(arguments: [true, false]) func theSessionTellsOfAnUnlockToo(seesItAtOnce: Bool) async {
        await Harness.run { harness in
            harness.isLocked = seesItAtOnce
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            harness.isLocked = true
            harness.workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            harness.isLocked = false
            await harness.move(600, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// Should macOS name the key otherwise one day, it says of every lock that there is none.
    @Test(arguments: [false, nil]) func aLockThatTheSessionNeverShowedIsNotTakenForOver(isLocked: Bool?) async {
        await Harness.run { harness in
            harness.isLocked = isLocked
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
        }
    }

    /// What was seen of one lock says nothing of the next.
    @Test func eachLockHasToBeSeen() async {
        await Harness.run { harness in
            harness.isLocked = true
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            harness.locks.post(name: PanelDesktop.unlocked, object: nil)
            harness.isLocked = false
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
        }
    }

    /// Gauge can start, or the setting be turned on, while the Mac is locked: nothing told of that.
    @Test(arguments: [false, true]) func startedWhileLockedItWaitsForTheUnlock(isTold: Bool) async {
        await Harness.run(isOn: false) { harness in
            harness.isLocked = true
            harness.settings.isEnabled = true
            harness.settings.opensAtEdge = true
            harness.watcher.apply()
            await harness.move(700, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            harness.isLocked = false
            if isTold { harness.locks.post(name: PanelDesktop.unlocked, object: nil) }
            await harness.move(600, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }

    /// Nothing tells that a Space is over, so the next movement there counts.
    @Test func anotherSpaceEndsOnlyTheWait() async {
        await Harness.run { harness in
            await harness.move(700, 0)
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 0)
            await harness.move(701, 0)
            await harness.pass(0.3)
            #expect(harness.panel.openings == 1)
        }
    }
}
