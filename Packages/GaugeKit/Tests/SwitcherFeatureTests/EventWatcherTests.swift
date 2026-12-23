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

    /// The event taps this process has with macOS. macOS takes a moment to drop one that has gone,
    /// such as an earlier test's, so tests look at which are new and not at how many there are.
    private var taps: Set<UInt32> {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &list, &count) == .success else { return [] }
        return Set(list.prefix(Int(count)).filter { $0.tappingProcess == getpid() }.map(\.eventTapID))
    }

    @Test(.enabled(if: AXIsProcessTrusted()))
    func stoppingLeavesNoTapBehind() async throws {
        let before = taps
        for _ in 0..<5 {
            let earlier = taps
            let watcher = listener()
            #expect(watcher.start())
            #expect(taps.subtracting(earlier).count == 2)
            watcher.stop()
        }
        // macOS takes a moment to notice.
        for _ in 0..<200 where !taps.isSubset(of: before) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(taps.isSubset(of: before))
    }

    @Test(.enabled(if: AXIsProcessTrusted()))
    func aRealTapSaysWhetherItWorks() throws {
        let watcher = listener()
        let tap = try #require(watcher.realTap(for: [.keyDown], options: .listenOnly))
        #expect(!tap.isEnabled)
        tap.setEnabled(true)
        #expect(tap.isEnabled)
        tap.setEnabled(false)
        #expect(!tap.isEnabled)
        tap.setEnabled(true)
        tap.invalidate()
        #expect(!tap.isEnabled)
        #expect(watcher.start() && watcher.start() && watcher.setWatching(true) && watcher.revive())
        watcher.stop()
    }

    private func listener() -> EventWatcher {
        EventWatcher(
            table: ShortcutTable([:]), makeTap: { $0.realTap(for: $1, options: .listenOnly) }, onSignal: { _ in })
    }
}

/// A tap that macOS stops, and perhaps doesn't let start again, when the test says so.
private final class FakeTap: EventTapping {
    var isAllowed = true
    private(set) var isEnabled = false
    private(set) var isGone = false

    func setEnabled(_ isEnabled: Bool) { self.isEnabled = isEnabled && isAllowed && !isGone }
    func source() -> CFRunLoopSource? { nil }
    func invalidate() {
        isGone = true
        isEnabled = false
    }
    /// As macOS does with a tap that answers too slowly, or, for good, once the permission has gone.
    func stop(forGood: Bool) {
        isAllowed = !forGood
        isEnabled = false
    }
}

/// What becomes of keys and scrolling when macOS stops a tap.
struct EventWatcherRevivalTests {
    private let keys = FakeTap()
    private let scrolling = FakeTap()

    private func watcher(onSignal: @escaping @Sendable (KeySignal) -> Void = { _ in }) -> EventWatcher {
        let (keys, scrolling) = (keys, scrolling)
        return EventWatcher(
            table: ShortcutTable([.apps: ShortcutSlot.apps.standard]),
            makeTap: { $1.contains(.scrollWheel) ? scrolling : keys }, onSignal: onSignal)
    }

    @Test func aStoppedTapIsStartedAgain() {
        let watcher = watcher()
        #expect(watcher.start() && !keys.isEnabled && watcher.revive() && !keys.isEnabled)
        #expect(watcher.setWatching(true) && keys.isEnabled && !scrolling.isEnabled)
        keys.stop(forGood: false)
        #expect(watcher.revive() && keys.isEnabled && !scrolling.isEnabled)
        // Not while standing aside.
        watcher.setWatching(false)
        #expect(watcher.revive() && !keys.isEnabled)
        watcher.stop()
        #expect(keys.isGone && scrolling.isGone && watcher.revive())
    }

    @Test func oneThatStaysOffIsReported() {
        let watcher = watcher()
        #expect(watcher.start() && watcher.setWatching(true))
        keys.stop(forGood: true)
        #expect(!watcher.revive() && !watcher.revive() && !watcher.setWatching(true))
        keys.isAllowed = true
        #expect(watcher.revive() && keys.isEnabled)
    }

    @Test func scrollingIsStartedAgainWhileTheSwitcherIsOpen() throws {
        let watcher = watcher()
        #expect(watcher.start() && watcher.setWatching(true))
        let tab = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: true))
        tab.flags = .maskCommand
        // Not Gauge's own, which it would leave alone.
        tab.setIntegerValueField(.eventSourceUnixProcessID, value: 1)
        #expect(watcher.handle(tab, .keyDown) && scrolling.isEnabled)
        scrolling.stop(forGood: false)
        #expect(watcher.revive() && scrolling.isEnabled && keys.isEnabled)
        // Without scrolling the switcher still works, so that is no reason to stand aside.
        scrolling.stop(forGood: true)
        #expect(watcher.revive() && !scrolling.isEnabled)
        watcher.close(session: 1)
        #expect(watcher.revive() && !scrolling.isEnabled)
    }

    @Test func withoutTheSecondTapTheFirstDoesNotStayBehind() {
        let keys = keys
        let watcher = EventWatcher(
            table: ShortcutTable([:]), makeTap: { $1.contains(.scrollWheel) ? nil : keys }, onSignal: { _ in })
        #expect(!watcher.start() && keys.isGone)
    }
}
