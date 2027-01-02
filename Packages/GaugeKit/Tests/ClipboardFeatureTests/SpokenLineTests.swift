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

    private static let notCleared = "Your history couldn't be cleared. Make room on your disk, then clear it again."

    /// Runs `body` with the line of a panel that is open and has one card. `expect` waits for all that was said.
    private func run(
        before: (PanelHarness) -> Void = { _ in },
        _ body: @MainActor (PanelHarness, _ expect: ([String], SourceLocation) async -> Void) async throws -> Void
    ) async throws {
        try await PanelHarness.run { harness async throws in
            harness.settings.isEnabled = true
            harness.recorder.apply()
            before(harness)
            try await harness.open(with: "a")
            let said = Said()
            let hosted = HostedView(HintBar(model: harness.model) { said.texts.append($0.text) }, width: 1_412)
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
