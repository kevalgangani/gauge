import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what a collection is called and what is in it.
@Suite struct ClipCollectionTests {
    typealias Harness = StoreHarness

    @Test func namesAreUniqueInAnyCase() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let work = try await store.addCollection(" Café ", .blue)
            #expect(work.name == "Café" && work.color == .blue)
            for name in ["Café", "CAFÉ", "cafe\u{301}", "\tcafé"] {
                await #expect(throws: CollectionNameError.taken) { try await store.addCollection(name, .red) }
            }
            await #expect(throws: CollectionNameError.empty) { try await store.addCollection(" \n", .red) }
            let other = try await store.addCollection("Other", .red)
            await #expect(throws: CollectionNameError.taken) {
                try await store.renameCollection(other.id, to: "café", .red)
            }
            await #expect(throws: CollectionNameError.empty) {
                try await store.renameCollection(other.id, to: "", .red)
            }
            // Its own name isn't taken.
            try await store.renameCollection(work.id, to: "CAFÉ", .pink)
            #expect(
                try await store.collections() == [
                    ClipCollection(id: work.id, name: "CAFÉ", color: .pink), other,
                ])
        }
    }

    @Test func itIsMadeWithItsItemsOrNotAtAll() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("a")
            let other = try harness.database()
            try other.execute("CREATE TRIGGER full BEFORE UPDATE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            await #expect(throws: ClipStoreError.self) {
                try await harness.store.addCollection("Work", .blue, with: [clip.id])
            }
            #expect(try await harness.store.collections().isEmpty)
            try other.execute("DROP TRIGGER full")
            let work = try await harness.store.addCollection("Work", .blue, with: [clip.id])
            #expect(try await harness.store.clip(clip.id)?.collectionID == work.id)
        }
    }

    @Test func deletingOneKeepsItsItems() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("a")
            let work = try await harness.store.addCollection("Work", .blue)
            try await harness.store.move([clip.id], toCollection: work.id)
            try await harness.store.deleteCollection(work.id)
            #expect(try await harness.store.collections().isEmpty)
            #expect(try await harness.store.clip(clip.id)?.collectionID == nil)
            #expect(try await harness.list() == ["a"])
        }
    }

    @Test func anItemIsInOneAtMost() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let clip = try await harness.save("a")
            let one = try await store.addCollection("One", .blue)
            let two = try await store.addCollection("Two", .red)
            try await store.move([clip.id], toCollection: one.id)
            try await store.move([clip.id], toCollection: two.id)
            #expect(try await harness.list(.collection(one.id)).isEmpty)
            #expect(try await harness.list(.collection(two.id)) == ["a"])
            // One that was deleted meanwhile takes nothing.
            await #expect(throws: ClipStoreError.self) { try await store.move([clip.id], toCollection: 1_000) }
            #expect(try await harness.list(.collection(two.id)) == ["a"])
            try await store.move([clip.id], toCollection: nil)
            #expect(try await store.clip(clip.id)?.collectionID == nil)
        }
    }
}
