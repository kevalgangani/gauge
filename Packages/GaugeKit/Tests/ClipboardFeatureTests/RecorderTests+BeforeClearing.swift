import Foundation
import GaugeTestSupport
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// A copy made in the half second before the user clears the history, which the timer hasn't seen yet.
extension RecorderTests {
    private func forbidDeleting(_ harness: Harness) throws {
        try harness.store.database().execute(
            "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END")
    }

    /// Has the store wait in the middle of saving "busy", and nothing else. Returns what ends when that is saved.
    private func keepBusy(_ harness: Harness) async -> Task<Void, any Error> {
        while let cleaning = harness.recorder.cleaning {
            await cleaning.value
            if harness.recorder.cleaning == cleaning { break }
        }
        harness.store.hold()
        let busy = Task { _ = try await harness.store.save("busy") }
        #expect(await waitUntil { harness.store.isHolding })
        return busy
    }

    /// It goes with the rest, and isn't read again and again for that.
    @Test(arguments: [false, true]) func aCopyJustBeforeTheClearingGoesToo(isHeldUp: Bool) async throws {
        try await Harness.run { harness async throws in
            await harness.copy("old")
            harness.store.wait(1)
            harness.mac.copy("just before")
            if isHeldUp {
                // The timer looks while the clearing is still to come.
                let busy = await keepBusy(harness)
                let clearing = Task { try await harness.recorder.clearHistory() }
                #expect(await waitUntil { harness.recorder.clearing != nil })
                let looking = Task { await harness.recorder.check() }
                #expect(await waitUntil { harness.mac.reads.count == 2 })
                harness.store.letGo()
                try await busy.value
                try await clearing.value
                await looking.value
            } else {
                try await harness.recorder.clearHistory()
            }
            for _ in 0..<3 { await harness.recorder.check() }
            #expect(try await harness.list().isEmpty)
            #expect(harness.mac.reads.count == 2)
            await harness.copy("new")
            #expect(try await harness.list() == ["new"])
        }
    }

    /// Nothing was cleared, so it is saved like any other, by the app that was in front then.
    @Test func aCopyJustBeforeAClearingThatFailsIsSaved() async throws {
        try await Harness.run { harness async throws in
            await harness.copy("old")
            try forbidDeleting(harness)
            harness.store.wait(1)
            harness.mac.copy("just before")
            let app = harness.mac.app
            await #expect(throws: ClipStoreError.self) { try await harness.recorder.clearHistory() }
            harness.mac.app = ClipSource(bundleID: "com.example.other", name: "Other")
            for _ in 0..<3 { await harness.recorder.check() }
            #expect(try await harness.list() == ["just before", "old"])
            #expect(harness.mac.reads == [app, app])
        }
    }

    /// The one before was replaced on the clipboard, so only the later one is read.
    @Test(arguments: [false, true]) func aCopyWhileTheClearingRunsStays(afterAnother: Bool) async throws {
        try await Harness.run { harness async throws in
            let busy = await keepBusy(harness)
            if afterAnother { harness.mac.copy("just before") }
            let clearing = Task { try await harness.recorder.clearHistory() }
            #expect(await waitUntil { harness.recorder.clearing != nil })
            harness.mac.copy("during")
            harness.store.letGo()
            try await busy.value
            try await clearing.value
            await harness.recorder.check()
            #expect(try await harness.list() == ["during"])
            #expect(harness.mac.reads.count == 1)
        }
    }

    /// The copy before it is still being read when both the next one and the clearing come.
    @Test func aCopyJustBeforeTheClearingGoesTooWhileAnotherIsRead() async throws {
        try await Harness.run { harness async throws in
            let gate = Gate()
            harness.mac.whileWaiting = { if $0 == .milliseconds(100) { await gate.wait() } }
            harness.mac.copy("first")
            let looking = Task { await harness.recorder.check() }
            #expect(await waitUntil { gate.waiting == 1 })
            harness.mac.copy("just before")
            try await harness.recorder.clearHistory()
            gate.open()
            await looking.value
            for _ in 0..<3 { await harness.recorder.check() }
            #expect(try await harness.list().isEmpty)
            #expect(harness.mac.reads.count == 1)
        }
    }

    /// An app may empty the clipboard before the clearing and write to it after. That is one copy, made before.
    @Test func aCopyThatIsFilledAfterTheClearingGoesToo() async throws {
        try await Harness.run { harness async throws in
            harness.mac.copy(.nothing)
            try await harness.recorder.clearHistory()
            await harness.recorder.check()
            harness.mac.fill("late")
            await harness.recorder.check()
            #expect(try await harness.list().isEmpty)
        }
    }

    /// Nothing is read then, and nothing of it later.
    @Test func aCopyBeforeTheClearingIsntTakenUpAfterAPause() async throws {
        try await Harness.run { harness async throws in
            harness.recorder.isPaused = true
            harness.mac.copy("paused")
            try forbidDeleting(harness)
            try await harness.recorder.clearHistory()
            harness.recorder.isPaused = false
            await harness.recorder.check()
            #expect(harness.mac.reads.isEmpty)
            #expect(try await harness.list().isEmpty)
        }
    }
}
