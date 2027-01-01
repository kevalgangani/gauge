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
            let folder = harness.store.directory.appending(path: "Blobs")
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.mac.copy(String(repeating: "lost ", count: 20_000))
            await harness.recorder.check()
            await harness.open()
            try await write(panel: harness.model, named: "empty-cannot-save")
            harness.model.problem = .loading
            try await write(panel: harness.model, named: "empty-cannot-load")
        }
    }
}
