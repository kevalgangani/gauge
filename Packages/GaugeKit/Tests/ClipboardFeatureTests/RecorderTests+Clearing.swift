import Foundation
import GaugeTestSupport
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// Clear History, with the tool on or off, and what is left of it to do.
extension RecorderTests {
    private static let quiet = Duration.seconds(10)

    private func cleaned(_ recorder: Recorder) async {
        while let cleaning = recorder.cleaning {
            await cleaning.value
            if recorder.cleaning == cleaning { return }
        }
    }

    private func owes(_ harness: Harness) throws -> Bool {
        try harness.store.database().scalarInteger(ClipSchema.owesClearing) != nil
    }

    /// Clears, and stops before the rewrite.
    private func clearHalfway(_ harness: Harness) async throws {
        try await harness.store.save("cleared")
        let store = harness.store.store
        let request = await store.interrupter.request()
        store.interruptCleaning()
        try await store.clear(since: request)
        #expect(try owes(harness))
    }

    /// Whether `body` stops a rewrite that was asked for before.
    private func stops(_ harness: Harness, _ body: () async -> Void) async -> Bool {
        let interrupter = await harness.store.store.interrupter
        let request = interrupter.request()
        await body()
        return interrupter.accepting(since: request) { interrupter.isStopped }
    }

    /// A recorder as after a start of Gauge, with a store that isn't open.
    private func restarted(_ harness: Harness) -> Recorder {
        Recorder(
            mac: harness.mac.mac, settings: harness.settings, store: harness.store.another(),
            helper: PictureHelper(program: nil))
    }

    @Test func clearingWorksWhileTheToolIsOff() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("a")
            let recorder = restarted(harness)
            recorder.apply()
            try await recorder.clearHistory()
            #expect(try await harness.list().isEmpty)
            await cleaned(recorder)
            #expect(try !owes(harness))
            #expect(!harness.store.files.hasClearing)
            #expect(await !recorder.store.isOpen)
        }
    }

    @Test func clearingSaysWhatWentWrong() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let file = harness.store.parent.appending(path: "file")
            try Data().write(to: file)
            let store = ClipStore(directory: file.appending(path: "Clipboard"))
            let recorder = Recorder(
                mac: harness.mac.mac, settings: harness.settings, store: store, helper: PictureHelper(program: nil))
            await #expect(throws: (any Error).self) { try await recorder.clearHistory() }
        }
    }

    @Test(arguments: [false, true]) func aClearingIsFinishedAtTheNextStart(isOn: Bool) async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await clearHalfway(harness)
            let lost = harness.store.files.url(of: try harness.store.files.write(Data([1]), to: .blobs))
            harness.settings.isEnabled = isOn
            let recorder = restarted(harness)
            recorder.apply()
            await cleaned(recorder)
            #expect(try !owes(harness))
            #expect(!harness.store.files.hasClearing)
            #expect(!FileManager.default.fileExists(atPath: lost.path))
            #expect(await recorder.store.isOpen == isOn)
            await recorder.flush()
        }
    }

    /// As long as it is off and nothing is left to do, the history isn't even opened.
    @Test func nothingIsOpenedWhileItIsOff() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let recorder = restarted(harness)
            recorder.apply()
            recorder.holdCleaning()
            recorder.resumeCleaning()
            await cleaned(recorder)
            #expect(await !recorder.store.isOpen)
        }
    }

    @Test(arguments: [false, true]) func turningItOffStopsNoClearing(waits: Bool) async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness.recorder)
            try await clearHalfway(harness)
            let gate = Gate()
            harness.mac.whileWaiting = { if $0 == Self.quiet { await gate.wait() } }
            if waits {
                await harness.copy("a")
                #expect(await waitUntil { gate.waiting == 1 })
            }
            harness.settings.isEnabled = false
            harness.recorder.apply()
            await cleaned(harness.recorder)
            #expect(try !owes(harness))
            gate.open()
        }
    }

    /// Nothing else would try again while it is off.
    @Test func aClearingThatFailedIsTriedAgainWhileItIsOff() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let gate = Gate()
            harness.mac.whileWaiting = { if $0 == .seconds(3_600) { await gate.wait() } }
            try await harness.store.save("a")
            harness.store.setFreeSpace(StoreHarness.tooLittleToRewrite)
            try await harness.recorder.clearHistory()
            #expect(await waitUntil { gate.waiting == 1 })
            #expect(try owes(harness))
            harness.store.setFreeSpace()
            harness.store.wait(3_600)
            let last = harness.recorder.cleaning
            gate.open()
            #expect(await waitUntil { harness.recorder.cleaning != last })
            await cleaned(harness.recorder)
            #expect(try !owes(harness))
        }
    }

    /// What the user saw go is gone when Gauge quits. The rest can take seconds, and is done at the next start.
    @Test func quittingWaitsForTheDeletionOnly() async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness.recorder)
            try await harness.store.save("a")
            harness.store.hold()
            let busy = Task { try await harness.store.save("busy") }
            #expect(await waitUntil { harness.store.isHolding })
            let clearing = Task { try await harness.recorder.clearHistory() }
            #expect(await waitUntil { harness.recorder.clearing != nil })
            var hasEnded = false
            let ending = Task {
                await harness.recorder.flush()
                hasEnded = true
            }
            for _ in 0..<1_000 { await Task.yield() }
            #expect(!hasEnded)
            harness.store.letGo()
            await ending.value
            #expect(try await harness.list().isEmpty)
            #expect(harness.store.files.hasClearing)
            _ = try await busy.value
            try await clearing.value
            await cleaned(harness.recorder)
            #expect(try owes(harness))
        }
    }

    /// The first one still runs when the user asks again, and then copies something.
    @Test func whatIsCopiedAfterTheSecondClearingStays() async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness.recorder)
            harness.store.hold()
            let busy = Task { try await harness.store.save("busy") }
            #expect(await waitUntil { harness.store.isHolding })
            var tasks: [Task<Void, any Error>] = []
            for _ in 0..<2 {
                let last = harness.recorder.clearing
                tasks.append(Task { try await harness.recorder.clearHistory() })
                #expect(await waitUntil { harness.recorder.clearing != last })
            }
            let copy = Task { await harness.copy("later") }
            #expect(await waitUntil { !harness.mac.reads.isEmpty })
            harness.store.letGo()
            _ = try await busy.value
            for task in tasks { try await task.value }
            await copy.value
            #expect(try await harness.list() == ["later"])
        }
    }

    private static let forbidDeleting =
        "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END"

    /// A clearing from before the start still can't be done. The copy is saved, and the user is told once.
    @Test func aLateClearingThatFailsIsToldAndStopsNoCopy() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("cleared")
            try harness.store.noteClearing()
            let database = try harness.store.database()
            try database.execute(Self.forbidDeleting)
            harness.settings.isEnabled = true
            let recorder = restarted(harness)
            var told = 0
            recorder.onFailedClearing = { _ in told += 1 }
            recorder.apply()
            await cleaned(recorder)
            #expect(!recorder.hasFailedToClear)
            for text in ["a", "b"] {
                harness.store.wait(1)
                harness.mac.copy(text)
                await recorder.check()
                #expect(recorder.status == .saving)
                #expect(await waitUntil { recorder.hasFailedToClear })
            }
            #expect(told == 1)
            #expect(try await harness.list() == ["b", "a", "cleared"])
            try database.execute("DROP TRIGGER stop")
            await cleaned(recorder)
            #expect(recorder.hasFailedToClear)
            try await recorder.clearHistory()
            #expect(!recorder.hasFailedToClear)
            #expect(told == 1)
            #expect(try await harness.list().isEmpty)
            await recorder.flush()
        }
    }

    /// The same words each time, also when a part of it is deleted.
    @Test func aClearingThatFailsIsTold() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            for number in 0..<450 { try await harness.store.save("text \(number)") }
            let database = try harness.store.database()
            try database.execute(
                "CREATE TRIGGER stop BEFORE DELETE ON clips WHEN OLD.id = 440 BEGIN SELECT RAISE(ABORT, ''); END")
            var told = 0
            harness.recorder.onFailedClearing = { _ in told += 1 }
            for number in 1...2 {
                await #expect(throws: ClipStoreError.self) { try await harness.recorder.clearHistory() }
                #expect(harness.recorder.hasFailedToClear)
                #expect(told == number)
            }
            let left = try await harness.store.store.count(.all, kind: nil, matching: "")
            #expect(left > 0)
            #expect(left < 450)
            #expect(!harness.store.files.hasClearing || harness.store.files.clearing == nil)
            try database.execute("DROP TRIGGER stop")
            try await harness.recorder.clearHistory()
            #expect(!harness.recorder.hasFailedToClear)
            #expect(try await harness.list().isEmpty)
        }
    }

    /// Otherwise the history would stay open, and be opened every hour for good.
    @Test func aNoteThatStaysKeepsNothingOpen() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("cleared")
            try harness.store.noteClearing()
            try harness.store.keepNote(true)
            defer { try? harness.store.keepNote(false) }
            let recorder = restarted(harness)
            recorder.apply()
            await cleaned(recorder)
            #expect(try await harness.list().isEmpty)
            #expect(harness.store.files.hasClearing)
            #expect(await !recorder.store.isOpen)
            #expect(harness.mac.waits.isEmpty)
        }
    }

    @Test(arguments: [290.0, 310]) func afterFiveMinutesAClearingStartsRightAfterACopy(age: Double) async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness.recorder)
            try await clearHalfway(harness)
            harness.store.wait(age)
            let gate = Gate()
            harness.mac.whileWaiting = { if $0 == Self.quiet { await gate.wait() } }
            #expect(await stops(harness) { await harness.copy("a") })
            await cleaned(harness.recorder)
            #expect(try owes(harness) == (age < 300))
            #expect(try await harness.list() == ["a"])
            gate.open()
        }
    }

    @Test func afterTenMinutesAClearingGivesWayToThePanelOnly() async throws {
        try await Harness.run { harness async throws in
            await cleaned(harness.recorder)
            try await clearHalfway(harness)
            harness.store.wait(610)
            #expect(await !stops(harness) { await harness.copy("a") })
            await cleaned(harness.recorder)
            #expect(try !owes(harness))
            try await clearHalfway(harness)
            harness.store.wait(610)
            #expect(await stops(harness) { harness.recorder.giveWay() })
            #expect(await stops(harness) { harness.recorder.holdCleaning() })
            harness.recorder.resumeCleaning()
            await cleaned(harness.recorder)
            #expect(try !owes(harness))
        }
    }
}
