import Foundation
import Testing

@testable import ClipboardFeature

/// What is kept of the helper's pictures while the panel is closed, and for how long.
extension PictureHelperTests {
    private static func save(_ data: Data, in window: WindowHarness) async throws -> Int64 {
        let form = ClipForm(type: "org.webmproject.webp", data: data)
        let copied = Copied(kind: .image, text: "", forms: [form], source: ClipSource())
        return try await window.harness.store.store.save(copied).id
    }

    @Test @MainActor func itsPicturesAreKeptUntilTheirItemIsDeleted() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(1, 1), "answer")
            let helper = PictureHelper(program: folder.program)
            try await WindowHarness.run(helper: helper) { window async throws in
                let id = try await Self.save(Self.webP, in: window)
                for _ in 0..<2 {
                    try await window.open(with: "text")
                    #expect(await keeps(1, helper))
                    try await Task.sleep(for: .milliseconds(100))
                    window.controller.close()
                }
                #expect(folder.starts == 1)
                // While it is closed, and not by the panel.
                try await window.harness.store.store.delete([id])
                #expect(await keeps(0, helper))
            }
        }
    }

    /// What is pinned stays, and so does its picture.
    @Test @MainActor func clearHistoryEmptiesThem() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(1, 1), "answer")
            let helper = PictureHelper(program: folder.program)
            try await WindowHarness.run(helper: helper) { window async throws in
                let store = window.harness.store.store
                let pinned = try await Self.save(Self.webP, in: window)
                try await store.setPinned(true, [pinned])
                _ = try await Self.save(Self.webP + Data([0]), in: window)
                try await window.open(with: "text")
                #expect(await keeps(2, helper))
                window.controller.close()
                try await window.harness.recorder.clearHistory()
                #expect(await keeps(1, helper))
                // It isn't made again.
                try await window.open(with: "other")
                try await Task.sleep(for: .milliseconds(100))
                #expect(folder.starts == 2)
            }
        }
    }

    @Test @MainActor func itsPicturesAreForgottenWhenTheToolIsTurnedOff() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(50, 25), "answer")
            let helper = PictureHelper(program: folder.program)
            try await PanelHarness.run { harness async throws in
                let model = harness.model
                let tool = Clipboard(
                    settings: model.settings, recorder: model.recorder, store: model.store,
                    temporaryFolder: folder.url, helper: helper, readText: { _ in nil })
                _ = await helper.picture(.init(id: 1, file: nil), Self.wanted, date: .now) { Self.webP }
                #expect(await helper.count == 1)
                model.settings.isEnabled = false
                tool.apply()
                #expect(await keeps(0, helper))
                await tool.flush()
            }
        }
    }

    /// Its item can be deleted, or the tool turned off, before there is anything to make a picture of.
    @Test func whatIsForgottenWhileItIsReadIsntKept() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(50, 25), "answer")
            let helper = PictureHelper(program: folder.program)
            let picture = await helper.picture(.init(id: 1, file: nil), Self.wanted, date: .now) {
                await helper.forgetAll()
                return Self.webP
            }
            #expect(picture?.width == 50)
            #expect(await helper.count == 0)
        }
    }

    /// Whether it keeps so many pictures soon.
    private func keeps(_ count: Int, _ helper: PictureHelper) async -> Bool {
        let end = ContinuousClock.now + .seconds(5)
        while await helper.count != count {
            guard .now < end else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}
