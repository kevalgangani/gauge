import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What the panel says when it is empty or something is wrong.
extension PanelPictureTests {
    @Test func linesAboutPreviews() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            harness.model.problem = .skippedLink
            try await write(panel: harness.model, named: "panel-skipped-link")
            harness.model.problem = .noPreview
            try await write(panel: harness.model, named: "panel-no-preview")
        }
    }

    /// Also where only the first line has room.
    @Test(arguments: [ClearingFailure.noRoom, .other])
    func linesAboutAClearing(_ failure: ClearingFailure) async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            harness.recorder.failedClearing = failure
            let name = "panel-not-cleared-" + (failure == .noRoom ? "no-room" : "busy")
            try await write(panel: harness.model, named: name)
            try await write(panel: harness.model, named: name + "-narrow", width: 600)
        }
    }

    /// The line at the bottom on the smallest screens: what is wrong in full, and as many of the keys as fit.
    @Test func linesInANarrowPanel() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            func draw(_ name: String) async throws {
                try await write(panel: model, named: "line-" + name, width: 996)
            }
            try await draw("keys")
            for (name, problem) in [
                ("failed", PanelProblem.action), ("too-long", .tooLong), ("skipped-link", .skippedLink),
                ("no-preview", .noPreview),
            ] {
                model.problem = problem
                try await draw(name)
            }
            model.problem = nil
            harness.recorder.failedClearing = .noRoom
            try await draw("not-cleared")
            harness.recorder.failedClearing = nil
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.recorder.isPaused = true
            try await draw("paused")
            harness.mac.access = .denied
            harness.recorder.isPaused = false
            try await draw("no-access")
            harness.mac.access = .allowed
            await harness.recorder.check()
            try await harness.stopSaving()
            try await draw("cannot-save")
        }
    }

    @Test func emptyPanels() async throws {
        try await Harness.run { harness async throws in
            await harness.open()
            let model = harness.model
            try await write(panel: model, named: "empty-history")
            model.filter = .pinned
            try await write(panel: model, named: "empty-pinned")
            model.search = "harbor"
            try await write(panel: model, named: "empty-no-matches")
            model.search = ""
            let collection = try await harness.store.store.addCollection("Travel", .mint)
            model.filter = .collection(collection.id)
            await model.settle()
            try await write(panel: model, named: "empty-collection")
            model.filter = .all
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.recorder.isPaused = true
            try await write(panel: model, named: "empty-paused")
            harness.mac.access = .denied
            harness.recorder.isPaused = false
            try await write(panel: model, named: "empty-access-denied")
        }
    }

    @Test func emptyWhenNothingCanBeSaved() async throws {
        try await Harness.run { harness async throws in
            harness.settings.isEnabled = true
            harness.recorder.apply()
            try await harness.stopSaving()
            await harness.open()
            try await write(panel: harness.model, named: "empty-cannot-save")
            harness.model.problem = .loading
            try await write(panel: harness.model, named: "empty-cannot-load")
        }
    }
}
