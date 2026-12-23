import ApplicationServices
import CoreGraphics
import Testing

@testable import SwitcherFeature

/// Reading events, and that a real event tap, which here can only listen, goes away again.
@Suite(.serialized)
struct EventWatcherTests {
    private func event(_ key: CGKeyCode, isDown: Bool, _ flags: CGEventFlags) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown))
        event.flags = flags
        return event
    }

    @Test func keysAreRead() throws {
        let down = try event(48, isDown: true, [.maskCommand, .maskAlphaShift, .maskNonCoalesced])
        down.setIntegerValueField(.eventSourceUnixProcessID, value: 1)
        #expect(KeyEvent(down, .keyDown) == KeyEvent(kind: .pressed(isRepeat: false), keyCode: 48, modifiers: .command))
        down.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        #expect(KeyEvent(down, .keyDown)?.kind == .pressed(isRepeat: true))
        #expect(KeyEvent(down, .keyUp)?.kind == .released)
        down.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(getpid()))
        #expect(KeyEvent(down, .keyDown)?.isOwn == true)
    }

    @Test func eachSideOfAModifierIsToldApart() throws {
        func kind(_ key: CGKeyCode, _ flags: UInt64) throws -> KeyEvent.Kind? {
            KeyEvent(try event(key, isDown: true, CGEventFlags(rawValue: flags)), .flagsChanged)?.kind
        }
        let command = CGEventFlags.maskCommand.rawValue
        #expect(try kind(0x37, command | 0x08) == .modifier(isDown: true))
        // The left ⌘ goes up while the right one stays down.
        #expect(try kind(0x37, command | 0x10) == .modifier(isDown: false))
        #expect(try kind(0x37, 0) == .modifier(isDown: false))
        #expect(try kind(0x37, command) == .modifier(isDown: true))
        // Caps Lock.
        #expect(try kind(0x39, 0) == nil)
    }

    @Test func scrollingIsRead() throws {
        let wheel = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0))
        let notch = ScrollEvent(wheel)
        #expect(!notch.isContinuous && notch.forward > 0 && notch.phase == .none && notch.momentum == .none)
        let pad = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 7, wheel3: 0))
        pad.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.changed.rawValue))
        let movement = ScrollEvent(pad)
        #expect(movement.isContinuous && movement.forward < 0 && movement.phase == .moved)
        pad.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        pad.setIntegerValueField(
            .scrollWheelEventMomentumPhase, value: Int64(CGMomentumScrollPhase.end.rawValue))
        #expect(ScrollEvent(pad).momentum == .ended)
    }

    /// How many event taps this process has with macOS.
    private var taps: Int {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return 0 }
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &list, &count) == .success else { return 0 }
        return list.prefix(Int(count)).filter { $0.tappingProcess == getpid() }.count
    }

    @Test(.enabled(if: AXIsProcessTrusted()))
    func stoppingLeavesNoTapBehind() async throws {
        let before = taps
        for _ in 0..<5 {
            let watcher = EventWatcher(table: ShortcutTable([:]), options: .listenOnly) { _ in }
            #expect(watcher.start())
            #expect(taps == before + 2)
            #expect(!watcher.revive())
            watcher.stop()
        }
        // macOS takes a moment to notice.
        for _ in 0..<200 where taps != before { try await Task.sleep(for: .milliseconds(10)) }
        #expect(taps == before)
    }

    @Test(.enabled(if: AXIsProcessTrusted()))
    func watchingIsStartedAgainOnlyWhileItIsWanted() {
        let watcher = EventWatcher(table: ShortcutTable([:]), options: .listenOnly) { _ in }
        #expect(watcher.start() && watcher.start())
        #expect(!watcher.revive())
        watcher.setWatching(true)
        #expect(watcher.revive())
        watcher.setWatching(false)
        #expect(!watcher.revive())
        watcher.stop()
        #expect(!watcher.revive())
    }
}
