import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what becomes of a picture whose size is still being found out, and of what was copied after it, when the user
/// changes something meanwhile.
@Suite(.serialized) @MainActor struct WaitingCopiesTests {
    private typealias Harness = RecorderHarness

    /// Copies a picture, runs `meanwhile` while it waits for its size, and returns what is saved in the end. Each time
    /// `copy` is called, a text is copied that waits behind it.
    private func saved(
        _ meanwhile:
            @MainActor (RecorderHarness, _ copy: @MainActor (String) async throws -> Void) async throws -> Void,
        then: @MainActor (RecorderHarness) async throws -> Void = { _ in }
    ) async throws -> [String] {
        var saved: [String] = []
        let script = #"cat > /dev/null; while [ ! -e go ]; do sleep 0.02; done; printf "30 20""#
        try await PictureHelperTests.inFolder(script) { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .seconds(20))
            try await Harness.run(helper: helper) { harness async throws in
                let tiff = try PictureHelperTests.picture(30, 20, type: "public.tiff")
                let form = ClipForm(type: "public.tiff", data: tiff)
                harness.mac.copy(.copied(Copied(kind: .image, text: "picture", forms: [form], source: ClipSource())))
                var checks = [Task { await harness.recorder.check() }]
                #expect(await waitUntil { folder.starts == 1 })
                var announced = 0
                harness.recorder.onSave = { _ in announced += 1 }
                try await meanwhile(harness) { text in
                    harness.mac.copy(text)
                    let reads = harness.mac.reads.count
                    checks.append(Task { await harness.recorder.check() })
                    #expect(await waitUntil { harness.mac.reads.count > reads })
                    // It gets as far as it can.
                    try await Task.sleep(for: .milliseconds(50))
                }
                try folder.save(Data(), "go")
                for check in checks { await check.value }
                try await then(harness)
                saved = try await harness.store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 10)
                    .map { $0.kind == .image ? "picture" : $0.excerpt }
                // What isn't saved makes no sound either. These two weren't copied.
                #expect(announced == saved.filter { !["old", "other"].contains($0) }.count)
            }
        }
        return saved
    }

    @Test func withoutAnyChangeAllAreSaved() async throws {
        #expect(try await saved { _, copy in try await copy("b") } == ["b", "picture"])
    }

    /// What was copied before it counts as cleared, and what comes after it is saved.
    @Test func whatWaitsWhenTheHistoryIsClearedIsNotSaved() async throws {
        let saved = try await saved { harness, copy in
            try await copy("before")
            try await harness.store.store.clear()
            try await copy("after")
        }
        #expect(saved == ["after"])
    }

    // MARK: Clear History

    /// Makes the clearing of anything fail, until it is taken away.
    private static let forbidDeleting =
        "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END"

    /// The same through what the user does, also when the clearing is still to come in the store.
    @Test(arguments: [false, true]) func whatWaitsGoesWithClearHistory(_ isStoreSlow: Bool) async throws {
        let saved = try await saved { harness, copy in
            let store = harness.store
            try await store.save("old")
            try await copy("before")
            guard isStoreSlow else {
                try await harness.recorder.clearHistory()
                return try await copy("after")
            }
            store.hold()
            let other = Task { try await store.store.touch([1]) }
            #expect(await waitUntil { store.isHolding })
            let clearing = Task { try await harness.recorder.clearHistory() }
            for _ in 0..<20 { await Task.yield() }
            try await copy("after")
            store.letGo()
            try await clearing.value
            try await other.value
        }
        #expect(saved == ["after"])
    }

    /// Then all that was there is there still, and the picture is no exception.
    @Test func whatWaitsIsSavedWhenTheClearingFails() async throws {
        let saved = try await saved { harness, copy in
            try await harness.store.save("old")
            let database = try harness.store.database()
            try database.execute(Self.forbidDeleting)
            try await copy("before")
            await #expect(throws: ClipStoreError.self) { try await harness.recorder.clearHistory() }
            try await copy("after")
            #expect(harness.recorder.hasFailedToClear)
        }
        #expect(saved == ["after", "before", "picture", "old"])
    }

    /// The one that works is enough, whatever became of the other.
    @Test(arguments: [false, true]) func oneClearingOfTwoIsEnough(_ isFirst: Bool) async throws {
        let saved = try await saved { harness, copy in
            try await harness.store.save("old")
            let database = try harness.store.database()
            for works in [isFirst, !isFirst] {
                try database.execute(works ? "DROP TRIGGER IF EXISTS stop" : Self.forbidDeleting)
                if !works { try await harness.store.save("other") }
                try? await harness.recorder.clearHistory()
            }
            try await copy("after")
        }
        #expect(saved == (isFirst ? ["after", "other"] : ["after"]))
    }

    /// The rewrite after the clearing gives way to what waited, and isn't forgotten.
    @Test func theRestOfTheClearingIsDoneAfterIt() async throws {
        func owes(_ harness: Harness) throws -> Bool {
            try harness.store.database().scalarInteger(ClipSchema.owesRewrite) != nil
        }
        let saved = try await saved { harness, _ in
            try await harness.store.save("old")
            let isRewriting = await harness.store.holdRewrite(after: 1)
            try await harness.recorder.clearHistory()
            #expect(await waitUntil { isRewriting() })
        } then: { harness in
            #expect(await waitUntil { (try? owes(harness)) == false })
        }
        #expect(saved.isEmpty)
    }

    /// One from before the start is of what was there then.
    @Test func aLateClearingIsNotOfWhatWaits() async throws {
        let saved = try await saved { harness, copy in
            try await harness.store.save("old")
            try await copy("b")
            try harness.store.noteClearing()
            await harness.store.store.loadClearing()
        }
        #expect(saved == ["b", "picture"])
    }

    /// Quitting waits for both, and for no size.
    @Test(arguments: [true, false]) func quittingDuringAClearing(_ works: Bool) async throws {
        try await PictureHelperTests.inFolder("exec sleep 60") { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .seconds(50))
            try await Harness.run(helper: helper) { harness async throws in
                try await harness.store.save("old")
                if !works { try harness.store.database().execute(Self.forbidDeleting) }
                let tiff = try PictureHelperTests.picture(30, 20, type: "public.tiff")
                let form = ClipForm(type: "public.tiff", data: tiff)
                harness.mac.copy(.copied(Copied(kind: .image, text: "", forms: [form], source: ClipSource())))
                let check = Task { await harness.recorder.check() }
                #expect(await waitUntil { folder.starts == 1 })
                let clearing = Task { try await harness.recorder.clearHistory() }
                #expect(await waitUntil { harness.recorder.clearing != nil })
                let start = ContinuousClock.now
                await harness.recorder.flush()
                #expect(ContinuousClock.now - start < .seconds(10))
                // Nothing comes after it.
                #expect(try await harness.list() == (works ? [] : ["", "old"]))
                await check.value
                _ = await clearing.result
                #expect(try await harness.list() == (works ? [] : ["", "old"]))
            }
        }
    }

    @Test func aTextThatIsBeingReadWhenTheHistoryIsClearedIsNotSaved() async throws {
        try await Harness.run { harness async throws in
            let store = harness.store.store
            harness.mac.whileWaiting = { _ in try? await store.clear() }
            await harness.copy("before")
            #expect(try await harness.list().isEmpty)
            harness.mac.whileWaiting = { _ in }
            await harness.copy("after")
            #expect(try await harness.list() == ["after"])
        }
    }

    /// As with a copy that is being read then. It makes no difference that it goes on later.
    @Test(arguments: [true, false], [true, false])
    func whatWaitsWhenItStopsIsNotSaved(pauses: Bool, goesOn: Bool) async throws {
        let saved = try await saved { harness, copy in
            @MainActor func set(_ isRunning: Bool) {
                if pauses {
                    harness.recorder.isPaused = !isRunning
                } else {
                    harness.settings.isEnabled = isRunning
                    harness.recorder.apply()
                }
            }
            try await copy("before")
            set(false)
            guard goesOn else { return }
            set(true)
            try await copy("after")
        }
        #expect(saved == (goesOn ? ["after"] : []))
    }

    @Test func nothingIsSavedFromAnAppThatIsListedMeanwhile() async throws {
        let saved = try await saved { harness, copy in
            harness.mac.app = ClipSource(bundleID: "com.example.other")
            try await copy("b")
            harness.settings.skippedApps = ["com.example.front"]
        }
        #expect(saved == ["b"])
    }

    /// Its mark can't be seen any more, as something else was copied since.
    @Test(arguments: [true, false]) func whatIsFromAnotherDeviceIsDroppedOnceThatIsOff(staysOn: Bool) async throws {
        let saved = try await saved { harness, copy in
            harness.settings.savesOtherDevices = true
            harness.mac.whileReading = { harness.mac.isRemote = true }
            try await copy("remote")
            harness.mac.whileReading = {}
            try await copy("b")
            harness.settings.savesOtherDevices = staysOn
        }
        #expect(saved == (staysOn ? ["b", "remote", "picture"] : ["b", "picture"]))
    }

    @Test func aMarkThatComesMeanwhileCounts() async throws {
        let saved = try await saved { harness, _ in harness.mac.isMarked = true }
        #expect(saved.isEmpty)
    }

    /// The mark is of what is on the clipboard now, and says nothing of what was there before.
    @Test func theMarkOfALaterCopyIsNotTheirs() async throws {
        let saved = try await saved { harness, copy in
            try await copy("b")
            harness.mac.copy("private")
            harness.mac.isMarked = true
        }
        #expect(saved == ["b", "picture"])
    }
}
