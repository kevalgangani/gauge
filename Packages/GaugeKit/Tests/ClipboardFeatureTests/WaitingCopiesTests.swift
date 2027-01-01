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
        _ meanwhile: @MainActor (RecorderHarness, _ copy: @MainActor (String) async throws -> Void) async throws -> Void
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
                saved = try await harness.store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 10)
                    .map { $0.kind == .image ? "picture" : $0.excerpt }
                // What isn't saved makes no sound either.
                #expect(announced == saved.count)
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
