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
}
