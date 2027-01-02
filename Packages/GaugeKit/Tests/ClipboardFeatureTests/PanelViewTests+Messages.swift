import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What the panel says when it is empty or something is wrong.
extension PanelViewTests {
    @Test(arguments: [Recorder.Status.paused, .needsAccess(.denied), .cannotSave])
    func itSaysWhyNothingIsSaved(_ status: Recorder.Status) async throws {
        try await PanelHarness.run { harness async throws in
            harness.settings.isEnabled = true
            if case .needsAccess(let access) = status { harness.mac.access = access }
            harness.recorder.apply()
            if status == .paused { harness.recorder.isPaused = true }
            if status == .cannotSave {
                try await harness.stopSaving()
            }
            #expect(harness.recorder.status == status)
            await harness.open()
            let hosted = host(harness.model)
            let (title, button): (String, String?) =
                switch status {
                case .paused: ("Saving is paused", "Resume Saving")
                case .needsAccess: ("Not saving yet", "Open System Settings")
                default: ("New items aren't being saved", nil)
                }
            @MainActor func says(_ found: [AccessibilityElement]) -> Bool {
                found.contains { $0.spoken.contains(title) }
            }
            let empty = try await hosted.elements(until: says)
            #expect(says(empty))
            // Once, and not in the line below too.
            #expect(empty.filter { $0.canBePressed && $0.label == button }.count == (button == nil ? 0 : 1))
            try await harness.store.save("old", from: "Notes")
            let full = try await hosted.elements { says($0) && !cards(in: $0).isEmpty }
            #expect(says(full) && !cards(in: full).isEmpty)
            guard let button else { return }
            try #require(full.first { $0.canBePressed && $0.label == button }).press()
            if status == .paused {
                #expect(!harness.recorder.isPaused)
            } else {
                #expect(harness.mac.settingsOpened == 1)
            }
        }
    }

    @Test func anEmptyListSaysWhatToDo() async throws {
        try await PanelHarness.run { harness async throws in
            await harness.open()
            let model = harness.model
            #expect(PanelMessage.forEmptyList(of: model) == .nothingCopied)
            model.filter = .pinned
            #expect(PanelMessage.forEmptyList(of: model) == .nothingPinned)
            model.filter = .collection(1)
            #expect(PanelMessage.forEmptyList(of: model) == .emptyCollection)
            model.search = "x"
            #expect(PanelMessage.forEmptyList(of: model) == .noMatches)
            (model.search, model.kind) = ("", .image)
            #expect(PanelMessage.forEmptyList(of: model) == .noMatches)
            PanelMessage.noMatches.run(model)
            #expect(model.filter == .all && model.search.isEmpty && model.kind == nil)
            model.problem = .loading
            #expect(PanelMessage.forEmptyList(of: model) == .cannotLoad)
        }
    }

    @Test func theLineBelowSaysWhatWentWrong() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            #expect(PanelMessage.forLine(of: harness.model) == nil)
            harness.model.problem = .action
            let found = try await host(harness.model).elements()
            #expect(found.contains { $0.spoken.contains("That didn't work") })
            #expect(found.contains { $0.text == "1 item" })
        }
    }

    /// As long as it is so, and why as well: the first line alone wouldn't help.
    @Test(arguments: [ClearingFailure.noRoom, .other])
    func theLineSaysThatTheHistoryCouldntBeCleared(_ failure: ClearingFailure) async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let title = "Your history couldn't be cleared"
            let detail = failure == .noRoom ? "Make room on your disk, then clear the history again." : "Try again."
            @MainActor func says(_ found: [AccessibilityElement]) -> Bool {
                found.contains { $0.spoken.contains(title) && $0.spoken.contains(detail) }
            }
            let hosted = host(harness.model)
            #expect(!says(try await hosted.elements()))
            let database = try harness.store.database()
            if failure == .noRoom { harness.store.setFreeSpace(0) } else { try database.execute("BEGIN IMMEDIATE") }
            await #expect(throws: ClipStoreError.self) { try await harness.recorder.clearHistory() }
            if failure == .noRoom { harness.store.setFreeSpace() } else { try database.execute("COMMIT") }
            #expect(harness.recorder.failedClearing == failure)
            #expect(says(try await hosted.elements(until: says)))
            // Saving is paused too, which the user knows.
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.recorder.isPaused = true
            #expect(says(try await hosted.elements()))
            try await harness.recorder.clearHistory()
            let after = try await hosted.elements { !says($0) }
            #expect(!says(after) && after.contains { $0.spoken.contains("Saving is paused") })
        }
    }

    /// That copies are lost comes before what wasn't cleared, and that before what the user paused.
    @Test func theLineSaysTheWorstFirst() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let (model, recorder) = (harness.model, harness.recorder)
            harness.settings.isEnabled = true
            recorder.apply()
            recorder.failedClearing = .noRoom
            try await harness.stopSaving()
            #expect(PanelMessage.forLine(of: model) == .cannotSave)
            recorder.isPaused = true
            #expect(PanelMessage.forLine(of: model) == .notCleared(.noRoom))
            recorder.hideFailedClearing()
            #expect(PanelMessage.forLine(of: model) == .paused)
            model.problem = .action
            #expect(PanelMessage.forLine(of: model) == .failed)
        }
    }

    /// What an empty list says above isn't said below, but what else is wrong is.
    @Test func anEmptyListLeavesTheLineForTheRest() async throws {
        try await PanelHarness.run { harness async throws in
            await harness.open()
            harness.settings.isEnabled = true
            harness.recorder.apply()
            try await harness.stopSaving()
            #expect(PanelMessage.forEmptyList(of: harness.model) == .cannotSave)
            #expect(PanelMessage.forLine(of: harness.model) == nil)
            harness.recorder.failedClearing = .other
            #expect(PanelMessage.forLine(of: harness.model) == .notCleared(.other))
        }
    }

    /// The user can put away that the history couldn't be cleared, until it fails again, for whatever reason.
    @Test func whatWasntClearedCanBePutAway() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let hosted = host(harness.model)
            @MainActor func says(_ found: [AccessibilityElement]) -> Bool {
                found.contains { $0.spoken.contains("Your history couldn't be cleared") }
            }
            func fail() async {
                harness.store.setFreeSpace(0)
                await #expect(throws: ClipStoreError.self) { try await harness.recorder.clearHistory() }
                harness.store.setFreeSpace()
            }
            for _ in 0..<2 {
                await fail()
                let found = try await hosted.elements(until: says)
                #expect(says(found))
                try #require(found.first { $0.canBePressed && $0.label == "Hide Message" }).press()
                #expect(!says(try await hosted.elements { !says($0) }))
                // Whoever asks still hears that it isn't cleared.
                #expect(harness.recorder.hasFailedToClear)
            }
            // The other messages stay as long as they are true.
            harness.model.problem = .action
            let other = try await hosted.elements { $0.contains { $0.spoken.contains("That didn't work") } }
            #expect(!other.contains { $0.label == "Hide Message" })
        }
    }

    /// There is nothing to press: trying again is the same command.
    @Test(arguments: [
        (PanelProblem.skippedLink, "Gauge doesn't open links like this one"),
        (.noPreview, "Gauge couldn't get a preview"),
    ]) func theLineSaysWhyNoPreviewCame(_ problem: PanelProblem, _ title: String) async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "https://example.org/a")
            harness.model.problem = problem
            let message = try #require(PanelMessage.forLine(of: harness.model))
            #expect(message.detail == nil && message.button == nil)
            let found = try await host(harness.model).elements()
            #expect(found.contains { $0.spoken.contains(title) })
            #expect(!found.contains { $0.spoken.contains("That didn't work") })
        }
    }
}
