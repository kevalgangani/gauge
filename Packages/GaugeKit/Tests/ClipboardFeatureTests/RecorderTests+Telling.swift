import Foundation
import GaugeTestSupport
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// What the user is told when the history couldn't be cleared: why, as far as that helps, and once.
extension RecorderTests {
    private func cleaned(_ recorder: Recorder) async {
        while let cleaning = recorder.cleaning {
            await cleaning.value
            if recorder.cleaning == cleaning { return }
        }
    }

    /// A recorder that notes what it tells.
    private final class Told {
        var failures: [ClearingFailure] = []
    }

    private func told(by recorder: Recorder) -> Told {
        let told = Told()
        recorder.onFailedClearing = { told.failures.append($0) }
        return told
    }

    /// Making room helps only when that is missing.
    @Test func itSaysWhyItCouldntBeCleared() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let (recorder, told) = (harness.recorder, told(by: harness.recorder))
            try await harness.store.save("a")
            harness.store.setFreeSpace(0)
            await #expect(throws: ClipStoreError.self) { try await recorder.clearHistory() }
            #expect(recorder.failedClearing == .noRoom)
            harness.store.setFreeSpace()
            let database = try harness.store.database()
            try database.execute("BEGIN IMMEDIATE")
            await #expect(throws: ClipStoreError.database(code: 5)) { try await recorder.clearHistory() }
            #expect(recorder.failedClearing == .other)
            try database.execute("COMMIT")
            #expect(told.failures == [.noRoom, .other])
            try await recorder.clearHistory()
            #expect(!recorder.hasFailedToClear)
            await recorder.flush()
        }
    }

    private static let hour = Duration.seconds(3_600)

    /// Otherwise an hour is over at once, and the next try begins. Quitting ends the wait.
    private func waitTheWholeHour(_ harness: Harness) {
        harness.mac.whileWaiting = { if $0 == Self.hour { try? await Task.sleep(for: $0) } }
    }

    /// Nothing is copied while it is off, so nothing else would tell. It is tried again each hour, without a word,
    /// until it works.
    @Test func whileItIsOffALateClearingThatFailsIsToldOnce() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("cleared")
            try harness.store.noteClearing()
            let database = try harness.store.database()
            try database.execute("CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END")
            let recorder = Recorder(
                mac: harness.mac.mac, settings: harness.settings, store: harness.store.another(),
                helper: PictureHelper(program: nil))
            let told = told(by: recorder)
            var gate = Gate()
            harness.mac.whileWaiting = { if $0 == Self.hour { await gate.wait() } }
            recorder.apply()
            await cleaned(recorder)
            #expect(told.failures == [.other])
            #expect(recorder.hasFailedToClear)
            for isLast in [false, false, true] {
                #expect(await waitUntil { gate.waiting == 1 })
                if isLast { try database.execute("DROP TRIGGER stop") }
                let (last, old) = (recorder.cleaning, gate)
                gate = Gate()
                old.open()
                #expect(await waitUntil { recorder.cleaning != last })
                await cleaned(recorder)
            }
            #expect(told.failures == [.other])
            #expect(await waitUntil { !recorder.hasFailedToClear })
            #expect(try await harness.list().isEmpty)
            #expect(await !recorder.store.isOpen)
        }
    }

    /// The same when the history can't even be opened.
    @Test func whileItIsOffAHistoryThatCantBeOpenedForAClearingIsToldOnce() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("cleared")
            try harness.store.noteClearing()
            await harness.store.store.close()
            let (files, path) = (FileManager.default, harness.store.file.path)
            try files.setAttributes([.immutable: true], ofItemAtPath: path)
            defer { try? files.setAttributes([.immutable: false], ofItemAtPath: path) }
            let recorder = Recorder(
                mac: harness.mac.mac, settings: harness.settings, store: harness.store.another(),
                helper: PictureHelper(program: nil))
            let told = told(by: recorder)
            waitTheWholeHour(harness)
            recorder.apply()
            await cleaned(recorder)
            #expect(await !recorder.store.isOpen)
            #expect(told.failures == [.other])
            #expect(harness.store.files.clearing != nil)
            await recorder.flush()
        }
    }

    /// Turned on after that, a copy gives the clearing up. That is what the user was told already.
    @Test func whatWasToldWhileItWasOffIsntToldAgainAfterACopy() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await harness.store.save("cleared")
            try harness.store.noteClearing()
            try harness.store.database().execute(
                "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END")
            let recorder = Recorder(
                mac: harness.mac.mac, settings: harness.settings, store: harness.store.another(),
                helper: PictureHelper(program: nil))
            let told = told(by: recorder)
            waitTheWholeHour(harness)
            recorder.apply()
            await cleaned(recorder)
            harness.settings.isEnabled = true
            recorder.apply()
            await cleaned(recorder)
            harness.mac.copy("a")
            await recorder.check()
            await cleaned(recorder)
            #expect(try await harness.list() == ["a", "cleared"])
            #expect(harness.store.files.clearing == nil)
            for _ in 0..<5 { await Task { @MainActor in }.value }
            #expect(told.failures == [.other])
            #expect(recorder.hasFailedToClear)
            await recorder.flush()
        }
    }
}
