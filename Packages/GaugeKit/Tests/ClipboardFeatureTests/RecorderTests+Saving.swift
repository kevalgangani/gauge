import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What is saved by which settings, when it is cleaned, and what happens when Gauge quits.
extension RecorderTests {
    // MARK: Saving

    @Test func theRulesOfTheSettingsApply() async throws {
        try await Harness.run { harness async throws in
            harness.mac.isMarked = true
            harness.settings.skippedApps = ["COM.example.Front"]
            await harness.copy("a")
            #expect(try await harness.list().isEmpty)
            harness.settings.skippedApps = []
            harness.settings.skipsPrivate = false
            harness.mac.whileWaiting = { _ in harness.mac.isMarked = true }
            await harness.copy("b")
            #expect(try await harness.list() == ["b"])
        }
    }

    @Test func copiesFromOtherDevicesAreSavedOnlyIfTheUserWantsThat() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in harness.mac.isRemote = true }
            for isOn in [false, true] {
                harness.settings.savesOtherDevices = isOn
                await harness.copy("a")
                #expect(try await harness.list() == (isOn ? ["a"] : []))
            }
        }
    }

    @Test func itTellsWhatItSaved() async throws {
        try await Harness.run { harness async throws in
            var saved: [String] = []
            harness.recorder.onSave = { saved.append($0.excerpt) }
            await harness.copy("a")
            harness.mac.copy(.nothing)
            await harness.recorder.check()
            harness.mac.copy(.skipped)
            await harness.recorder.check()
            await harness.copy("a")
            #expect(saved == ["a", "a"])
        }
    }

    @Test func theSoundPlaysOnlyWhenOnAndSaved() async throws {
        try await Harness.run { harness async throws in
            await harness.copy("a")
            #expect(harness.mac.sounds == 0)
            harness.settings.playsSound = true
            harness.mac.copy(.skipped)
            await harness.recorder.check()
            #expect(harness.mac.sounds == 0)
            await harness.copy("b")
            #expect(harness.mac.sounds == 1)
        }
    }

    @Test func aStoreThatFailsSaysSo() async throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: "gauge-clipboard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: parent) }
        // A file, where nothing can be put in.
        try Data().write(to: parent)
        let mac = MadeUpMac()
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        settings.isEnabled = true
        settings.playsSound = true
        let store = ClipStore(directory: parent.appending(path: "Clipboard"))
        let recorder = Recorder(mac: mac.mac, settings: settings, store: store, helper: PictureHelper(program: nil))
        recorder.apply()
        // It already tries when it starts.
        await recorder.cleaning?.value
        #expect(recorder.status == .cannotSave)
        mac.copy("lost")
        await recorder.check()
        #expect(recorder.status == .cannotSave && mac.sounds == 0)
        // It goes on looking.
        #expect(mac.tickers.contains(Self.watching))
        try FileManager.default.removeItem(at: parent)
        mac.copy("saved")
        await recorder.check()
        #expect(recorder.status == .saving && mac.sounds == 1)
        #expect(try await store.count(.all, kind: nil, matching: "") == 1)
        await recorder.flush()
        await recorder.cleaning?.value
    }

    // MARK: Cleaning

    @Test func cleaningRunsAtTheStartAndEveryHour() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let probe = try harness.store.database()
            harness.settings.keepsFor = .day
            func saveOld() async throws {
                try await harness.store.save("old")
                harness.store.wait(90_000)
            }
            try await saveOld()
            harness.settings.isEnabled = true
            harness.recorder.apply()
            await harness.recorder.cleaning?.value
            #expect(try await harness.list().isEmpty)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            // Also while it saves nothing.
            harness.recorder.isPaused = true
            try await saveOld()
            harness.mac.fire(3_600)
            await harness.recorder.cleaning?.value
            #expect(try await harness.list().isEmpty)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    @Test func aCleaningAfterACopyLeavesTheFileAsItIs() async throws {
        try await Harness.run { harness async throws in
            harness.settings.keepsFor = .day
            await harness.copy("old")
            await harness.recorder.cleaning?.value
            harness.store.wait(90_000)
            await harness.copy("new")
            await harness.recorder.cleaning?.value
            #expect(try await harness.list() == ["new"])
            #expect(try harness.store.database().scalarInteger(ClipSchema.owesRewrite) == 1)
        }
    }

    // MARK: Quitting

    @Test func whatIsBeingSavedIsSavedBeforeGaugeQuits() async throws {
        try await Harness.run { harness async throws in
            harness.mac.copy("last")
            var flush: Task<Void, Never>?
            harness.mac.whileWaiting = { _ in
                flush = Task { await harness.recorder.flush() }
                await Task.yield()
            }
            harness.mac.fire(0.5)
            #expect(await waitUntil { flush != nil })
            await flush?.value
            #expect(try await harness.list() == ["last"])
            // Nothing begins any more.
            #expect(harness.mac.tickers.isEmpty)
            await harness.copy("late")
            #expect(harness.mac.reads.count == 1)
        }
    }

    /// Turns the recorder on with a history whose file is to be rewritten, and waits for the middle of that, where it
    /// stays until something stops it.
    private func startRewrite(_ harness: Harness) async throws {
        try await harness.store.store.delete([try await harness.store.save("old").id])
        let isRewriting = await harness.store.holdRewrite()
        harness.settings.isEnabled = true
        harness.recorder.apply()
        #expect(await waitUntil { isRewriting() })
    }

    private func owesRewrite(_ harness: Harness) throws -> Bool {
        try harness.store.database().scalarInteger(ClipSchema.owesRewrite) != nil
    }

    /// Writing the file anew can take seconds, and Gauge has two.
    @Test func quittingStopsARewrite() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await startRewrite(harness)
            await harness.recorder.flush()
            await harness.recorder.cleaning?.value
            #expect(try owesRewrite(harness))
        }
    }

    /// Nothing is read while a copy waits for the store, so the next ones would be lost.
    @Test func aCopyStopsARewrite() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await startRewrite(harness)
            await harness.copy("a")
            await harness.recorder.cleaning?.value
            #expect(try await harness.list().first == "a")
            #expect(try owesRewrite(harness))
            harness.mac.fire(3_600)
            await harness.recorder.cleaning?.value
            #expect(try !owesRewrite(harness))
        }
    }

    /// Runs `body` while a cleaning that is to rewrite the file waits for its turn.
    private func whileACleaningWaits(_ harness: Harness, _ body: () async -> Void) async throws {
        try await harness.store.store.delete([try await harness.store.save("old").id])
        harness.store.hold()
        let busy = Task { try await harness.store.save("busy") }
        #expect(await waitUntil { harness.store.isHolding })
        harness.settings.isEnabled = true
        harness.recorder.apply()
        // The cleaning gets as far as it can.
        try await Task.sleep(for: .milliseconds(50))
        await body()
        harness.store.letGo()
        _ = try await busy.value
    }

    @Test func quittingStopsACleaningThatWaits() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            try await whileACleaningWaits(harness) { await harness.recorder.flush() }
            await harness.recorder.cleaning?.value
            #expect(try owesRewrite(harness))
        }
    }

    @Test func aCopyStopsACleaningThatWaits() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            var copy: Task<Void, Never>?
            try await whileACleaningWaits(harness) {
                copy = Task { await harness.copy("a") }
                #expect(await waitUntil { !harness.mac.reads.isEmpty })
            }
            await copy?.value
            await harness.recorder.cleaning?.value
            #expect(try await harness.list().contains("a"))
            #expect(try owesRewrite(harness))
            harness.mac.fire(3_600)
            await harness.recorder.cleaning?.value
            #expect(try !owesRewrite(harness))
        }
    }

    /// Turned off while the store was opened for it.
    @Test func noCleaningBeginsOnceItIsOff() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            harness.settings.keepsFor = .day
            try await harness.store.save("stale")
            harness.store.wait(90_000)
            try await whileACleaningWaits(harness) {
                harness.settings.isEnabled = false
                harness.recorder.apply()
            }
            await harness.recorder.cleaning?.value
            #expect(try await harness.list() == ["busy", "stale"])
        }
    }
}
