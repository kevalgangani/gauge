import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what happens when the panel opens over a dropdown of Gauge. Gauge is the active app then, and gives the focus
/// back to the one before.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops) struct ClipPanelDropdownTests {
    typealias Harness = WindowHarness

    /// A dropdown of Gauge was open, so Gauge is the active app until the one before it has the focus again.
    @Test func openedOverADropdownItBelongsToTheAppBefore() async throws {
        try await Harness.run { harness async throws in
            harness.harness.mac.front = getpid()
            harness.givenBack = PanelHarness.app
            try await harness.open()
            #expect(harness.model.app == PanelHarness.app && harness.keyTakings == 1)
            // Gauge gives the focus away, and with it the panel loses the keyboard.
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.controller.isOpen)
            harness.harness.mac.front = PanelHarness.app
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            harness.center.post(name: NSApplication.didResignActiveNotification, object: nil)
            #expect(await waitUntil { harness.keyTakings == 2 })
            #expect(harness.controller.isOpen)
            harness.hasKeys = true
            for _ in 0..<50 { await Task.yield() }
            // From now on it is as always.
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
            #expect(harness.keyTakings == 2)
        }
    }

    @Test func anotherAppThanTheOneBeforeClosesItToo() async throws {
        try await Harness.run { harness async throws in
            harness.harness.mac.front = getpid()
            harness.givenBack = PanelHarness.app
            try await harness.open()
            harness.harness.mac.front = 7
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    /// Opens it with `texts` while Gauge is in front and is to give the focus back.
    private func open(_ harness: Harness, with texts: String...) async throws {
        for text in texts { try await harness.harness.store.save(text) }
        harness.harness.mac.front = getpid()
        harness.givenBack = PanelHarness.app
        try await harness.open()
    }

    /// The app before may have stopped responding. Then the panel closes as always again.
    @Test(arguments: [true, false])
    func anAppThatDoesntComeIsntWaitedForLong(hasKeys: Bool) async throws {
        try await Harness.run { harness async throws in
            try await open(harness)
            harness.hasKeys = hasKeys
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.controller.isOpen && harness.clickElsewhere != nil)
            harness.isPatient = false
            #expect(await waitUntil { harness.clickElsewhere == nil })
            if hasKeys {
                for _ in 0..<50 { await Task.yield() }
                #expect(harness.controller.isOpen)
                harness.hasKeys = false
                harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            }
            #expect(await waitUntil { !harness.controller.isOpen })
        }
    }

    @Test func aClickElsewhereClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await open(harness)
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            let click = try #require(harness.clickElsewhere)
            click()
            #expect(await waitUntil { !harness.controller.isOpen })
            #expect(harness.clickElsewhere == nil)
        }
    }

    @Test func clicksAreWatchedOnlyThen() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            #expect(harness.clickElsewhere == nil)
            harness.controller.close()
            try await open(harness)
            #expect(harness.clickElsewhere != nil)
            harness.controller.close()
            #expect(harness.clickElsewhere == nil)
        }
    }

    /// What a time that ran out belongs to an opening that is over.
    @Test func anOldWaitDoesNothingToTheNextOpening() async throws {
        try await Harness.run { harness async throws in
            try await open(harness)
            harness.controller.close()
            harness.harness.mac.whileWaiting = { _ in try? await Task.sleep(for: .seconds(60)) }
            try await open(harness)
            harness.isPatient = false
            try await Task.sleep(for: .milliseconds(20))
            #expect(harness.clickElsewhere != nil && harness.controller.isOpen)
        }
    }

    @Test func aPasteWaitsForTheApp() async throws {
        try await Harness.run { harness async throws in
            let mac = harness.harness.mac
            try await open(harness, with: "a")
            var steps = 0
            mac.whileWaiting = { duration in
                guard duration == .milliseconds(50) else { return await harness.wait(duration) }
                #expect(mac.log.isEmpty && !harness.controller.isOpen)
                steps += 1
                if steps == 3 { mac.front = PanelHarness.app }
            }
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { mac.log.contains("press") })
            #expect(steps == 3 && harness.harness.written == ["a"] && harness.harness.requests.notices.isEmpty)
        }
    }

    @Test func aPasteWaitsForASecondAtMost() async throws {
        try await Harness.run { harness async throws in
            let mac = harness.harness.mac
            try await open(harness, with: "a")
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.harness.requests.notices == [.copied] })
            #expect(mac.waits.filter { $0 == .milliseconds(50) }.count == 20)
            #expect(harness.harness.written == ["a"] && !mac.log.contains("press"))
        }
    }

    /// The user asked for the paste, so it goes ahead.
    @Test func anotherAppsCopyDuringTheWaitStopsNoPaste() async throws {
        try await Harness.run { harness async throws in
            let mac = harness.harness.mac
            try await open(harness, with: "a")
            var steps = 0
            mac.whileWaiting = { duration in
                guard duration == .milliseconds(50) else { return await harness.wait(duration) }
                steps += 1
                if steps == 1 { mac.copy("other") }
                if steps == 2 { mac.front = PanelHarness.app }
            }
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { mac.log.contains("press") })
            #expect(steps == 2 && harness.harness.written == ["a"] && harness.harness.requests.notices.isEmpty)
        }
    }
}
