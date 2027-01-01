import AppKit
import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

extension ClipStore {
    /// Saves `copied` and says how much work that was: the processor time, without the wait for other tests and the
    /// disk they share. Nothing in it suspends, so it is on one thread.
    fileprivate func timedSave(_ copied: Copied) throws -> (Clip, seconds: Double) {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        return (try save(copied), Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9)
    }
}

/// Pins how items are kept, changed and given back.
@Suite struct ClipStoreTests {
    typealias Harness = StoreHarness

    @Test func theNewestIsFirst() async throws {
        try await Harness.run { harness in
            for text in ["a", "b", "c"] { try await harness.save(text) }
            #expect(try await harness.list() == ["c", "b", "a"])
            // The clock doesn't count: it may be moved back.
            harness.wait(-10_000)
            try await harness.save("d")
            #expect(try await harness.list() == ["d", "c", "b", "a"])
            let page = try await harness.store.clips(.all, kind: nil, matching: "", offset: 1, limit: 2)
            #expect(page.map(\.excerpt) == ["c", "b"])
        }
    }

    @Test func listsOnlyWhatIsAskedFor() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let first = try await harness.save("first")
            let link = try await harness.save("https://a.com")
            try await harness.save("last")
            let collection = try await store.addCollection("Work", .blue)
            try await store.setPinned(true, [first.id, link.id])
            try await store.move([link.id], toCollection: collection.id)
            #expect(try await harness.list(.pinned) == ["https://a.com", "first"])
            #expect(try await harness.list(.pinned, kind: .text) == ["first"])
            #expect(try await harness.list(.collection(collection.id)) == ["https://a.com"])
            #expect(try await harness.list(kind: .link) == ["https://a.com"])
            #expect(try await store.count(.all, kind: nil, matching: "") == 3)
            #expect(try await store.count(.pinned, kind: .link, matching: "a.com") == 1)
            #expect(try await store.count(.all, kind: nil, matching: "first") == 1)
        }
    }

    @Test func copiedAgainItMovesToTheFrontAndKeepsItsPlace() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let first = try await store.save(Harness.copied("a", styles: "old", from: "Notes"))
            try await harness.save("b")
            let collection = try await store.addCollection("Work", .blue)
            try await store.rename(first.id, to: "Name")
            try await store.setPinned(true, [first.id])
            try await store.move([first.id], toCollection: collection.id)
            harness.wait(100)
            let again = try await store.save(Harness.copied("a", from: "Mail"))
            #expect(again.id == first.id && again.date == harness.now)
            #expect(again.name == "Name" && again.isPinned && again.collectionID == collection.id)
            #expect(again.source.name == "Mail" && !again.hasStyles && again.byteCount == 1)
            #expect(try await store.content(first.id) == Harness.copied("a", from: "Mail"))
            #expect(try await harness.list() == ["a", "b"])
            #expect(try await store.count(.all, kind: nil, matching: "") == 2)
        }
    }

    @Test func contentComesBackAsItWasCopied() async throws {
        try await Harness.run { harness in
            let store = harness.store
            var styled = Harness.copied("\u{FEFF}text\0 \u{1F469}\u{200D}\u{1F4BB}", styles: "rtf", from: "Notes")
            styled.source.bundleID = "com.example.notes"
            styled.isSecret = true
            let files = Copied(
                files: [
                    (URL(filePath: "/tmp/a.txt"), Data([1, 0, 2])), (URL(filePath: "/tmp/b.txt"), Data([3])),
                ], source: ClipSource(isOtherDevice: true))
            let long = String(repeating: "long ", count: 20_000)
            let all = [
                styled, Harness.picture(), files, Harness.copied(" https://a.com\n"), Harness.copied("#fa0"),
                Harness.copied(long, styles: long),
            ]
            for copied in all {
                let clip = try await store.save(copied)
                #expect(try await store.content(clip.id) == copied)
                #expect(clip.byteCount == copied.byteCount && clip.kind == copied.kind)
            }
            // The picture, the long text and its styles are above 64 KB.
            #expect(try harness.files("Blobs").count == 3)
            #expect(try await store.content(1_000) == nil)
        }
    }

    @Test func anExcerptIsShort() async throws {
        try await Harness.run { harness in
            let text = String(repeating: "x", count: 5_000_000)
            let (clip, seconds) = try await harness.store.timedSave(Harness.copied(text))
            #expect(seconds < 1)
            #expect(clip.excerpt.count == 2_000 && clip.characterCount == 5_000_000)
            // One character can have any number of accents.
            let accents = "a" + String(repeating: "\u{301}", count: 200_000)
            #expect(try await harness.save(accents).excerpt.utf8.count < 100_000)
        }
    }

    @Test func editingDropsStylesAndFindsTheKindAgain() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let clip = try await store.save(Harness.copied("x", styles: "rtf", from: "Notes"))
            try await harness.save("newer")
            #expect(clip.hasStyles)
            let edited = try await store.replaceText(clip.id, with: "https://a.com")
            #expect(edited.id == clip.id && edited.kind == .link && !edited.hasStyles)
            #expect(edited.date == clip.date)
            #expect(try await harness.list() == ["newer", "https://a.com"])
            #expect(try await store.content(clip.id) == Harness.copied("https://a.com", from: "Notes"))
            await #expect(throws: ClipStoreError.notFound) { try await store.replaceText(1_000, with: "a") }
        }
    }

    @Test func editedToATextThatIsThereItTakesItsPlace() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let other = try await harness.save("b")
            let edited = try await harness.save("a", isSecret: true)
            let work = try await store.addCollection("Work", .blue)
            try await store.rename(other.id, to: "Other")
            try await store.setPinned(true, [other.id])
            try await store.move([other.id], toCollection: work.id)
            try await store.rename(edited.id, to: "Mine")
            let result = try await store.replaceText(edited.id, with: "b")
            #expect(result.id == edited.id && result.name == "Mine" && result.isPinned)
            #expect(result.collectionID == work.id && result.isSecret)
            #expect(try await store.clip(other.id) == nil)
            #expect(try await store.count(.all, kind: nil, matching: "") == 1)
        }
    }

    @Test func editedToAHiddenTextItIsHiddenToo() async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await harness.save("hidden", isSecret: true)
            let edited = try await harness.save("shown")
            #expect(try await store.replaceText(edited.id, with: "hidden").isSecret)
            #expect(try await harness.list(matching: "hidden").isEmpty)
            // Unless the user said that it is to be shown.
            try await harness.save("secret", isSecret: true)
            let chosen = try await harness.save("chosen", isSecret: true)
            try await store.stopHiding(chosen.id)
            #expect(try await !store.replaceText(chosen.id, with: "secret").isSecret)
            #expect(try await harness.list(matching: "secret") == ["secret"])
        }
    }

    @Test func itemsGoToTheFrontInTheOrderGiven() async throws {
        try await Harness.run { harness in
            var ids: [Int64] = []
            for text in ["a", "b", "c", "d"] { ids.append(try await harness.save(text).id) }
            harness.wait(50)
            try await harness.store.touch([ids[1], ids[0], ids[1], 1_000])
            #expect(try await harness.list() == ["b", "a", "d", "c"])
            #expect(try await harness.store.clip(ids[0])?.date == harness.now)
        }
    }

    @Test func aBlankNameIsNone() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("a")
            try await harness.store.rename(clip.id, to: " Name ")
            #expect(try await harness.store.clip(clip.id)?.name == "Name")
            try await harness.store.rename(clip.id, to: " \n")
            #expect(try await harness.store.clip(clip.id)?.name == nil)
        }
    }

    @Test func whatTheUserShowedStaysShown() async throws {
        try await Harness.run { harness in
            let shown = try await harness.save("a", isSecret: true)
            #expect(shown.isSecret)
            // Hidden until the user says so, however it is copied next.
            #expect(try await harness.save("a").isSecret)
            try await harness.store.stopHiding(shown.id)
            #expect(try await !harness.save("a", isSecret: true).isSecret)
            // Saved while nothing was hidden, so nobody asked to see it.
            try await harness.save("b")
            #expect(try await harness.save("b", isSecret: true).isSecret)
        }
    }

    @Test func deletingTakesItsFilesAlong() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let picture = try await store.save(Harness.picture())
            let link = try await harness.save("https://a.com")
            let preview = LinkPreview(state: .ready, site: "a.com", tries: 1)
            try await store.setPreview(preview, image: Data([1]), icon: Data([2]), link.id)
            let kept = try await store.save(Harness.picture(2))
            #expect(try harness.files("Blobs").count == 2 && harness.files("Previews").count == 2)
            try await store.delete([picture.id, link.id])
            #expect(try harness.files("Blobs").count == 1 && harness.files("Previews").isEmpty)
            #expect(try await store.content(kept.id) == Harness.picture(2))
            // A number isn't used again, so what comes late for a deleted item can't reach another.
            try await store.delete([kept.id])
            #expect(try await harness.save("new").id > kept.id)
        }
    }

    @Test func onlyTheUserCanReadTheFiles() async throws {
        try await Harness.run { harness in
            let clip = try await harness.store.save(Harness.picture())
            let preview = LinkPreview(state: .ready, site: "", tries: 1)
            try await harness.store.setPreview(preview, image: Data([1]), icon: nil, clip.id)
            let manager = FileManager.default
            func mode(_ path: String) throws -> Int? {
                let item = harness.directory.appending(path: path).path
                return try manager.attributesOfItem(atPath: item)[.posixPermissions] as? Int
            }
            for folder in ["", "Blobs", "Previews"] { #expect(try mode(folder) == 0o700) }
            let files = try manager.subpathsOfDirectory(atPath: harness.directory.path)
                .filter { !["Blobs", "Previews"].contains($0) }
            // The database, its two companions, the picture and the preview.
            #expect(files.count == 5)
            for file in files { #expect(try mode(file) == 0o600, "\(file)") }
            let values = try harness.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
        }
    }

    @Test func itSaysWhenSomethingChanged() async throws {
        try await Harness.run { harness in
            var first = harness.store.changes().makeAsyncIterator()
            var second = harness.store.changes().makeAsyncIterator()
            try await harness.save("a")
            #expect(await first.next() != nil)
            #expect(await second.next() != nil)
        }
    }
}
