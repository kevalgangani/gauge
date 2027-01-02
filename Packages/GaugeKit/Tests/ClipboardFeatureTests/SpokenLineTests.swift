import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins that VoiceOver says what the line below the cards says, once each.
@MainActor
@Suite(.serialized) struct SpokenLineTests {
    private final class Said {
        var texts: [String] = []
    }

    private static let notCleared =
        "Your history couldn't be cleared. Make room on your disk, then clear the history again."

    /// Runs `body` with the line of a panel that is open and has one card. `expect` waits for all that was said.
    private func run(
        before: (PanelHarness) -> Void = { _ in }, rest: @escaping @MainActor () async -> Void = {},
        _ body: @MainActor (PanelHarness, _ expect: ([String], SourceLocation) async -> Void) async throws -> Void
    ) async throws {
        try await PanelHarness.run { harness async throws in
            harness.settings.isEnabled = true
            harness.recorder.apply()
            before(harness)
            try await harness.open(with: "a")
            let said = Said()
            let hosted = HostedView(
                HintBar(model: harness.model, announce: { said.texts.append($0.text) }, rest: rest), width: 1_412)
            _ = try await hosted.elements()
            try await body(harness) { texts, place in
                _ = await waitUntil { said.texts.count >= texts.count }
                // And nothing more with the next updates.
                _ = try? await hosted.elements()
                #expect(said.texts == texts, sourceLocation: place)
            }
        }
    }

    @Test func whatGoesWrongIsSaidEachTime() async throws {
        try await run { harness, expect in
            await expect([], #_sourceLocation)
            harness.model.fail()
            await expect(["That didn't work"], #_sourceLocation)
            harness.model.problem = nil
            await expect(["That didn't work"], #_sourceLocation)
            harness.model.fail(.tooLong)
            await expect(["That didn't work", "This text is too long to edit here."], #_sourceLocation)
        }
    }

    /// It can fail before SwiftUI draws that it was tried again.
    @Test func theSameFailureIsSaidAgain() async throws {
        try await run { harness, expect in
            for count in 1...3 {
                harness.model.problem = nil
                harness.model.fail()
                await expect(Array(repeating: "That didn't work", count: count), #_sourceLocation)
            }
        }
    }

    // MARK: In place of the cards

    private func search(_ text: String, _ harness: PanelHarness) async {
        harness.model.search = text
        await harness.model.settle()
    }

    @Test func thatNothingMatchesIsSaidOnceTheTypingRests() async throws {
        let gate = Gate()
        func wait() async { await gate.wait() }
        try await run(rest: wait) { harness, expect in
            for text in ["x", "xy", "xyz"] {
                let before = gate.waiting
                await search(text, harness)
                #expect(await waitUntil { gate.waiting > before })
                await expect([], #_sourceLocation)
            }
            gate.open()
            await expect(["No matches"], #_sourceLocation)
            // It is still so.
            await search("xyzz", harness)
            await expect(["No matches"], #_sourceLocation)
            await search("", harness)
            await expect(["No matches"], #_sourceLocation)
            await search("x", harness)
            await expect(["No matches", "No matches"], #_sourceLocation)
        }
    }

    @Test func whyThereAreNoCardsIsSaidOnce() async throws {
        try await run { harness, expect in
            harness.model.filter = .pinned
            await expect(["Nothing pinned"], #_sourceLocation)
            harness.model.filter = .all
            await harness.model.settle()
            await harness.model.delete(harness.model.clips.map(\.id))
            await expect(["Nothing pinned", "Nothing copied yet"], #_sourceLocation)
            // The list is empty for that reason now, and then the line says it.
            harness.recorder.isPaused = true
            await expect(["Nothing pinned", "Nothing copied yet", "Saving is paused"], #_sourceLocation)
            try await harness.store.save("b")
            #expect(await waitUntil { !harness.model.clips.isEmpty })
            await expect(["Nothing pinned", "Nothing copied yet", "Saving is paused"], #_sourceLocation)
        }
    }

    @Test func thatTheHistoryCantBeReadIsSaid() async throws {
        try await run { harness, expect in
            harness.model.clips = []
            harness.model.problem = .loading
            await expect(["The history can't be read"], #_sourceLocation)
        }
    }

    // MARK: What lasts

    /// Also when something else was in the line meanwhile, or no card was there.
    @Test func whatLastsIsSaidWhenItComes() async throws {
        func pause(_ harness: PanelHarness) { harness.recorder.isPaused = true }
        try await run(before: pause) { harness, expect in
            var texts = ["Saving is paused"]
            await expect(texts, #_sourceLocation)
            harness.model.fail()
            texts.append("That didn't work")
            await expect(texts, #_sourceLocation)
            harness.model.problem = nil
            harness.model.search = "none has this"
            await harness.model.settle()
            texts.append("No matches")
            await expect(texts, #_sourceLocation)
            harness.model.search = ""
            await harness.model.settle()
            await expect(texts, #_sourceLocation)
            // It is new then.
            harness.recorder.isPaused = false
            await expect(texts, #_sourceLocation)
            harness.recorder.isPaused = true
            texts.append("Saving is paused")
            await expect(texts, #_sourceLocation)
            // And for who opens the panel again.
            harness.model.didClose()
            await expect(texts, #_sourceLocation)
            await harness.open()
            texts.append("Saving is paused")
            await expect(texts, #_sourceLocation)
        }
    }

    /// A notice on the screen says that the history wasn't cleared, at the moment when it wasn't.
    @Test func whatANoticeSaysIsntSaidAgain() async throws {
        try await run { harness, expect in
            harness.recorder.failedClearing = .noRoom
            await expect([], #_sourceLocation)
            harness.model.didClose()
            await expect([], #_sourceLocation)
            await harness.open()
            await expect([Self.notCleared], #_sourceLocation)
        }
        // It stays said when something else was in the line for a while.
        func fail(_ harness: PanelHarness) { harness.recorder.failedClearing = .noRoom }
        try await run(before: fail) { harness, expect in
            await expect([Self.notCleared], #_sourceLocation)
            harness.model.fail()
            await expect([Self.notCleared, "That didn't work"], #_sourceLocation)
            harness.model.problem = nil
            await expect([Self.notCleared, "That didn't work"], #_sourceLocation)
        }
    }

    /// A dialog says itself why it couldn't save.
    @Test func whatADialogSaysIsntSaidAgain() async throws {
        try await run { harness, expect in
            await harness.model.perform(.rename)
            try #require(harness.model.form != nil)
            harness.model.fail()
            await expect([], #_sourceLocation)
        }
    }

    @Test func onlyWhatHasBeenSoWaits() {
        #expect([PanelMessage.paused, .noAccess, .notCleared(.noRoom), .nothingCopied].allSatisfy { $0.spoken.waits })
        #expect([PanelMessage.failed, .tooLong, .cannotSave, .noMatches].allSatisfy { !$0.spoken.waits })
    }
}
