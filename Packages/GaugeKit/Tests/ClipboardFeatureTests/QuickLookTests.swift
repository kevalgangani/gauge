import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what Quick Look shows, and its keys.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct QuickLookTests {
    typealias Harness = WindowHarness

    /// Every file in the store's folder.
    private func files(_ harness: Harness) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: harness.harness.store.directory.path).sorted()
    }

    @Test func spaceOpensAndClosesIt() async throws {
        try await Harness.run { harness async throws in
            let look = harness.controller.quickLook
            try await harness.open(with: "a", "b")
            let before = try files(harness)
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.content == .text("b", isWhole: true) })
            #expect(try harness.controller.isOpen && files(harness) == before)
            // Held, it stays.
            try harness.press(" ", kVK_Space, isARepeat: true)
            #expect(look.isOpen)
            try harness.press(" ", kVK_Space)
            #expect(!look.isOpen && harness.controller.isOpen && harness.model.search.isEmpty)
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.isOpen })
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!look.isOpen && harness.controller.isOpen)
            // In a search it is a space.
            harness.model.search = "b"
            await harness.model.settle()
            try harness.press(" ", kVK_Space)
            try await Task.sleep(for: .milliseconds(50))
            #expect(!look.isOpen)
        }
    }

    @Test func itFollowsTheArrowsAndPastes() async throws {
        try await Harness.run { harness async throws in
            let look = harness.controller.quickLook
            try await harness.open(with: "a", "b")
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.content == .text("b", isWhole: true) })
            try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad])
            #expect(await waitUntil { look.content == .text("a", isWhole: true) })
            // What is typed would go into a field that nobody sees.
            try harness.press("x", kVK_ANSI_X)
            #expect(try harness.press("p", kVK_ANSI_P, .command))
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.model.search.isEmpty && harness.model.clips.allSatisfy { !$0.isPinned })
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.harness.written == ["a"] })
            #expect(!harness.controller.isOpen && !look.isOpen)
        }
    }

    @Test func aHiddenItemStaysHidden() async throws {
        try await Harness.run { harness async throws in
            let look = harness.controller.quickLook
            try await harness.harness.store.save("sample-Token4f7A91c2", isSecret: true)
            try await harness.open(with: "a")
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.content == .text("a", isWhole: true) })
            try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad])
            #expect(await waitUntil { look.content == .hidden })
            try await harness.model.reveal(try #require(harness.model.selection.last))
            #expect(await waitUntil { look.content == .text("sample-Token4f7A91c2", isWhole: true) })
            harness.controller.close()
            #expect(!look.isOpen && look.content == .loading)
        }
    }

    /// It goes on with the item that is selected next, and closes when there is none.
    @Test(arguments: [false, true]) func whatIsGoneIsShownNoMore(_ isCleared: Bool) async throws {
        try await Harness.run { harness async throws in
            let (look, store) = (harness.controller.quickLook, harness.harness.store.store)
            try await harness.open(with: "a", "b")
            let (first, last) = (try harness.harness.id("a"), try harness.harness.id("b"))
            try await store.setPinned(true, [first])
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.content == .text("b", isWhole: true) })
            func remove(_ id: Int64) async throws {
                if isCleared { try await harness.harness.recorder.clearHistory() } else { try await store.delete([id]) }
            }
            try await remove(last)
            #expect(await waitUntil { look.content == .text("a", isWhole: true) })
            try await store.setPinned(false, [first])
            try await remove(first)
            #expect(await waitUntil { !look.isOpen })
            #expect(harness.controller.isOpen && look.content == .loading)
        }
    }

    @Test func eachKindIsShown() async throws {
        try await Harness.run { harness async throws in
            let look = harness.controller.quickLook
            try await Clips.withFiles(["a.txt", "b.txt"]) { files in
                let store = harness.harness.store
                _ = try await store.store.save(Clips.files(files))
                try await store.save("#FF0000")
                let chart = try #require(SampleClips.chartPicture)
                _ = try await store.store.save(
                    Copied(
                        kind: .image, text: "", forms: [ClipForm(type: "public.png", data: chart)],
                        source: ClipSource()))
                store.wait(1)
                let long = String(repeating: "x\n", count: QuickLook.limit / 2)
                try await harness.open(with: long + "x")
                harness.model.quickLook(try #require(harness.model.clips.first))
                #expect(await waitUntil { look.content == .text(long, isWhole: false) })
                harness.model.move(1)
                #expect(
                    await waitUntil {
                        if case .picture(let picture) = look.content { picture.width >= 1_000 } else { false }
                    })
                harness.model.move(1)
                #expect(await waitUntil { look.content == .color("#FF0000") })
                harness.model.move(1)
                #expect(
                    await waitUntil {
                        if case .files(let urls) = look.content {
                            urls.map(\.url.lastPathComponent) == ["a.txt", "b.txt"]
                        } else {
                            false
                        }
                    })
                for file in files { try FileManager.default.removeItem(at: file) }
                look.close()
                look.show(try #require(harness.model.clips.last))
                #expect(await waitUntil { look.content == .gone })
            }
        }
    }

    @Test func itHasNamesForVoiceOver() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            harness.model.quickLook(try #require(harness.model.clips.first))
            let content = try #require(harness.controller.quickLookWindow.panel.contentView)
            let found = try await HostedView.elements(in: content) { $0.contains { $0.label == "Close Quick Look" } }
            #expect(found.contains { $0.label == "Quick Look" })
            try #require(found.first { $0.label == "Close Quick Look" }).press()
            #expect(!harness.controller.quickLook.isOpen && harness.controller.isOpen)
        }
    }
}
