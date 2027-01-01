import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// No cleaning begins while the panel is open, as the store does one thing after the other.
extension RecorderTests {
    /// Waits for the cleanings, also for one that begins because another was put off.
    private func cleaned(_ harness: Harness) async {
        while let cleaning = harness.recorder.cleaning {
            await cleaning.value
            if harness.recorder.cleaning == cleaning { return }
        }
    }

    private func saveOld(_ harness: Harness) async throws {
        harness.settings.keepsFor = .day
        try await harness.store.save("old")
        harness.store.wait(90_000)
    }

    @Test func aCleaningWaitsUntilThePanelIsClosed() async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness)
            try await saveOld(harness)
            harness.recorder.holdCleaning()
            harness.mac.fire(3_600)
            await harness.copy("new")
            await cleaned(harness)
            #expect(try await harness.list() == ["new", "old"])
            harness.recorder.resumeCleaning()
            await cleaned(harness)
            #expect(try await harness.list() == ["new"])
            // It was the hourly one too.
            #expect(try harness.store.database().scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    /// It is the store's turn already, behind something else, when the panel opens.
    @Test func aCleaningInTheStoresQueueDoesntBegin() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await saveOld(harness)
            harness.store.hold()
            let busy = Task { try await harness.store.save("busy") }
            #expect(await waitUntil { harness.store.isHolding })
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.mac.fire(3_600)
            try await Task.sleep(for: .milliseconds(50))
            harness.recorder.holdCleaning()
            harness.store.letGo()
            _ = try await busy.value
            await cleaned(harness)
            #expect(try await harness.list() == ["busy", "old"])
            harness.recorder.resumeCleaning()
            await cleaned(harness)
            #expect(try await harness.list() == ["busy"])
        }
    }

    /// The panel was closed again before the cleaning noticed.
    @Test func openingAndClosingLosesNoCleaning() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await saveOld(harness)
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.recorder.holdCleaning()
            harness.recorder.resumeCleaning()
            await cleaned(harness)
            #expect(try await harness.list().isEmpty)
            #expect(try harness.store.database().scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    @Test func thePanelHoldsCleaningUntilItIsClosedAndHasPasted() async throws {
        try await PanelHarness.run { harness async throws in
            harness.settings.isEnabled = true
            harness.settings.keepsFor = .day
            harness.recorder.apply()
            await harness.recorder.cleaning?.value
            try await harness.store.save("old")
            harness.store.wait(90_000)
            try await harness.open(with: "a")
            harness.mac.fire(3_600)
            await harness.recorder.cleaning?.value
            #expect(try await harness.store.list() == ["a", "old"])
            var whilePasting: [String] = []
            harness.mac.keysAreDown = true
            harness.mac.whileWaiting = { _ in
                harness.mac.keysAreDown = false
                await harness.recorder.cleaning?.value
                whilePasting = (try? await harness.store.list()) ?? []
            }
            await harness.model.perform(.paste)
            #expect(whilePasting == ["a", "old"])
            await harness.recorder.cleaning?.value
            #expect(try await harness.store.list() == ["a"])
        }
    }

    // MARK: A clearing that gave way

    /// Has a rewrite finish just now, and then a clearing stop before its own.
    private func clearHalfway(_ harness: Harness) async throws {
        let store = harness.store.store
        await cleaned(harness)
        try await store.delete([try await harness.store.save("first").id])
        harness.mac.fire(3_600)
        await cleaned(harness)
        #expect(try !owesRewrite(harness.store))
        try await Self.clearHalfway(harness.store)
    }

    private static func clearHalfway(_ harness: StoreHarness) async throws {
        try await harness.save("cleared")
        let request = await harness.store.interrupter.request()
        harness.store.interruptCleaning()
        try await harness.store.clear(since: request)
        #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == 1)
    }

    private func owesRewrite(_ store: StoreHarness) throws -> Bool {
        try store.database().scalarInteger(ClipSchema.owesRewrite) != nil
    }

    @Test func aStoppedClearingIsDoneWhenThePanelCloses() async throws {
        try await Harness.run { harness async throws in
            try await clearHalfway(harness)
            harness.recorder.holdCleaning()
            harness.recorder.resumeCleaning()
            await cleaned(harness)
            #expect(try !owesRewrite(harness.store))
        }
    }

    /// Each copy puts it off, and then it is done once.
    @Test func aStoppedClearingIsDoneAWhileAfterTheLastCopy() async throws {
        try await Harness.run { harness async throws in
            try await clearHalfway(harness)
            var gates: [Gate] = []
            harness.mac.whileWaiting = { duration in
                guard duration == .seconds(10) else { return }
                let gate = Gate()
                gates.append(gate)
                await gate.wait()
            }
            await harness.copy("a")
            #expect(await waitUntil { gates.count == 1 })
            await harness.copy("b")
            #expect(await waitUntil { gates.count == 2 })
            await cleaned(harness)
            let last = harness.recorder.cleaning
            gates.first?.open()
            for _ in 0..<1_000 { await Task.yield() }
            #expect(harness.recorder.cleaning == last)
            #expect(try owesRewrite(harness.store))
            gates.last?.open()
            #expect(await waitUntil { harness.recorder.cleaning != last })
            await cleaned(harness)
            #expect(try !owesRewrite(harness.store))
            #expect(gates.count == 2)
        }
    }

    /// What is only old or deleted one by one waits for the hour, and nothing is set up for it.
    @Test func whatTheHourlyCleaningOwesIsntHurried() async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness)
            for _ in 0..<2 {
                try await harness.store.store.delete([try await harness.store.save("old").id])
                harness.recorder.holdCleaning()
                harness.recorder.resumeCleaning()
                await harness.copy("a")
                await cleaned(harness)
                #expect(try owesRewrite(harness.store))
            }
            #expect(!harness.mac.waits.contains(.seconds(10)))
        }
    }

    /// The panel can close before what was chosen is read, and that stops it again.
    @Test func copyingFromThePanelPutsAStoppedClearingOff() async throws {
        try await PanelHarness.run { harness async throws in
            try await Self.clearHalfway(harness.store)
            try await harness.open(with: "a")
            await harness.model.perform(.copy)
            #expect(await waitUntil { harness.mac.waits.contains(.seconds(10)) })
        }
    }
}
