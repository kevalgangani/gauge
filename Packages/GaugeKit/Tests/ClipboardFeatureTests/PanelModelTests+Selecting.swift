import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What is selected, and what is hidden.
extension PanelModelTests {
    // MARK: Selecting

    @Test func commandClickAddsInOrderAndShiftClickTakesTheRange() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c", "d", "e")
            let model = harness.model
            try harness.select("b", "e", "c")
            #expect(harness.selected == ["b", "e", "c"])
            model.select(try harness.id("e"), extending: true, range: false)
            #expect(harness.selected == ["b", "c"])
            model.select(try harness.id("d"), extending: false, range: false)
            model.select(try harness.id("b"), extending: false, range: true)
            #expect(harness.selected == ["d", "c", "b"])
            // From the same one again, to the other side.
            model.select(try harness.id("e"), extending: false, range: true)
            #expect(harness.selected == ["d", "e"])
            // The last one stays.
            model.select(try harness.id("a"), extending: false, range: false)
            model.select(try harness.id("a"), extending: true, range: false)
            #expect(harness.selected == ["a"])
            model.selectAll()
            #expect(harness.selected == ["e", "d", "c", "b", "a"])
        }
    }

    /// Clicked before the results came.
    @Test func whatTheSearchDoesntFindIsNotSelected() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "x1", "other", "x2")
            harness.model.search = "x"
            try harness.select("other")
            await harness.model.settle()
            #expect(harness.texts == ["x2", "x1"] && harness.selected == ["x2"])
            harness.model.search = ""
            try harness.select("x1")
            await harness.model.settle()
            #expect(harness.selected == ["x1"])
        }
    }

    @Test func anArrowRightAfterTypingIsForTheResults() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "x1", "x2", "other", "x3")
            model.search = "x"
            model.move(1)
            await model.perform(.copy)
            #expect(harness.written == ["x2"] && harness.selected == ["x2"])
            model.search = ""
            model.move(-1)
            model.move(1)
            await model.settle()
            #expect(harness.selected == ["x3"])
        }
    }

    @Test func aMenuWaitsForTheLastSearch() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "apple", "pear", "other")
            // Busy without a change, after which the list would be read at once.
            harness.store.hold()
            let busy = Task { try await harness.store.store.clean(keepsFor: 1_000_000, limit: .max) }
            #expect(await waitUntil { harness.store.isHolding })
            model.search = "apple"
            let asked = Task { await model.idsForMenu() }
            try await Task.sleep(for: .milliseconds(30))
            let gate = Gate()
            harness.mac.whileWaiting = { _ in await gate.wait() }
            model.search = "pear"
            harness.store.letGo()
            try await busy.value
            // The results of the first search would be there by now.
            try await Task.sleep(for: .milliseconds(30))
            gate.open()
            let ids = await asked.value
            await model.settle()
            let pear = try harness.id("pear")
            #expect(ids == [pear])
        }
    }

    /// One of the files is on a disk that doesn't answer.
    @Test func missingFilesAreFoundAlthoughOneHangs() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["slow.txt", "gone.txt"]) { files in
                let gone = try await harness.store.store.save(Clips.files([files[1]])).id
                _ = try await harness.store.store.save(Clips.files([files[0]]))
                try FileManager.default.removeItem(at: files[1])
                let hang = Hang()
                harness.model.files.find = { content, _ in
                    content.text == "slow.txt" ? await hang.wait(for: content) : await content.foundFiles()
                }
                await harness.open()
                #expect(await waitUntil { hang.count == 1 })
                harness.model.didClose()
                await harness.open()
                #expect(await waitUntil { harness.model.missing == [gone] })
                // Nobody waits for the same file twice.
                #expect(hang.count == 1)
                hang.letGo()
            }
        }
    }

    @Test func movingStopsAtTheEnds() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            harness.model.move(-1)
            #expect(harness.selected == ["c"])
            harness.model.move(1)
            harness.model.move(1)
            harness.model.move(1)
            #expect(harness.selected == ["a"])
            try harness.select("a", "b")
            harness.model.move(-1)
            #expect(harness.selected == ["c"])
        }
    }

    @Test func afterDeletingTheNextOneIsSelected() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c", "d")
            try harness.select("c")
            await harness.model.perform(.delete)
            #expect(harness.texts == ["d", "b", "a"] && harness.selected == ["b"] && harness.model.total == 3)
            try harness.select("a")
            await harness.model.perform(.delete)
            #expect(harness.selected == ["b"])
            #expect(try await harness.store.list() == ["d", "b"])
        }
    }

    // MARK: Hidden items

    @Test func hiddenTextIsHiddenAgainAfterClosing() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let id = try await harness.store.save("hunter2", isSecret: true).id
            await harness.open()
            #expect(harness.texts == [""])
            await model.perform(.showHidden)
            #expect(harness.texts == ["hunter2"] && model.revealed == [id])
            // Also after something changed.
            try await harness.store.save("b")
            #expect(await waitUntil { harness.texts == ["b", "hunter2"] })
            model.dialog = .edit(try #require(model.clips.last))
            model.didClose()
            #expect(harness.texts == ["b", ""] && model.revealed.isEmpty && model.dialog == nil)
            await harness.open()
            #expect(harness.texts == ["b", ""])
        }
    }

    /// Whatever a view does with the clip it gets, it can't show the text, nor how long it is.
    @Test func aHiddenClipHasNothingOfItsContent() async throws {
        try await Harness.run { harness async throws in
            let clip = try await harness.store.save("https://a.com/hunter2", isSecret: true)
            let preview = LinkPreview(state: .noImage, title: "hunter2", site: "a.com", tries: 1)
            try await harness.store.store.setPreview(preview, image: nil, icon: nil, clip.id)
            try await harness.store.store.rename(clip.id, to: "Mine")
            await harness.open()
            let hidden = try #require(harness.model.clips.first)
            #expect(!String(describing: hidden).contains("hunter2") && !String(describing: hidden).contains("a.com"))
            #expect(hidden.characterCount == 0 && hidden.byteCount == 0)
            #expect(hidden.isSecret && hidden.kind == .link && hidden.name == "Mine")
        }
    }

    @Test func aTextShownLateStaysHiddenOnceClosed() async throws {
        try await Harness.run { harness async throws in
            try await harness.store.save("hunter2", isSecret: true)
            await harness.open()
            let busy = await harness.keepStoreBusy()
            let showing = Task { await harness.model.perform(.showHidden) }
            try await Task.sleep(for: .milliseconds(30))
            harness.model.didClose()
            harness.store.letGo()
            try await busy.value
            await showing.value
            #expect(harness.texts == [""] && harness.model.revealed.isEmpty)
        }
    }
}
