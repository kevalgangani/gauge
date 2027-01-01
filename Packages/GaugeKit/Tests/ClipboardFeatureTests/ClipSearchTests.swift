import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what the search finds, and that what is hidden or deleted is out of it.
@Suite struct ClipSearchTests {
    typealias Harness = StoreHarness

    @Test(arguments: [
        ("REVENUE", "Monthly revenue"), ("ven", "Monthly revenue"), ("re", "Monthly revenue"),
        ("東京", "東京タワー"), ("अच्छ", "बहुत अच्छा"), ("100%", "100% sure"), ("\"a", "say \"a b\""), ("caf", "Café"),
        // Shorter and longer than three, other cases, accents written in two ways, and what SQL reads as a sign.
        ("É", "été"), ("ÉTÉ", "l'été"), ("caf\u{E9}", "Cafe\u{301}"), ("%", "5 %"), ("_", "a_b"), ("\\", "a\\b"),
        ("say \"a", "say \"a b\""), ("OR NOT", "or not"), ("after", "be\0after"), ("af", "be\0after"),
    ])
    func finds(_ query: String, _ text: String) async throws {
        try await Harness.run { harness in
            try await harness.save(text)
            try await harness.save("zzz")
            #expect(try await harness.list(matching: query) == [text])
            #expect(try await harness.store.count(.all, kind: nil, matching: query) == 1)
        }
    }

    @Test(arguments: ["%", "_", "a%b", "\\", "*", "\"", "content:abc", "ab\0", "rev*"])
    func aSignIsOnlyItself(_ query: String) async throws {
        try await Harness.run { harness in
            try await harness.save("Monthly revenue")
            #expect(try await harness.list(matching: query).isEmpty)
        }
    }

    @Test func everyWordMustBeThere() async throws {
        try await Harness.run { harness in
            try await harness.save("Monthly revenue")
            #expect(try await harness.list(matching: "rev month").count == 1)
            #expect(try await harness.list(matching: "rev year").isEmpty)
            #expect(try await harness.list(matching: " re  month\n").count == 1)
            #expect(try await harness.list(matching: "re year").isEmpty)
            #expect(try await harness.list(matching: " \n").count == 1)
        }
    }

    @Test func aVeryLongQueryIsNoError() async throws {
        try await Harness.run { harness in
            try await harness.save("a b")
            let words = String(repeating: "a b ", count: 50_000)
            #expect(try await harness.list(matching: words) == ["a b"])
            #expect(try await harness.list(matching: String(repeating: "%", count: 200_000)).isEmpty)
            #expect(try await harness.list(matching: String(repeating: "abc ", count: 50_000)).isEmpty)
        }
    }

    @Test func itLooksInNamesAppsFilesTitlesAndImages() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let named = try await harness.save("one", from: "Notes")
            try await store.rename(named.id, to: "Recipe")
            let files = Copied(files: [(URL(filePath: "/tmp/Budget.xlsx"), Data([1]))], source: ClipSource())
            let file = try await store.save(files)
            let link = try await harness.save("https://a.com/path")
            let preview = LinkPreview(state: .ready, title: "Welcome", site: "Example", tries: 1)
            try await store.setPreview(preview, image: nil, icon: nil, link.id)
            let picture = try await store.save(Harness.picture())
            try await store.setImageText("Exit here", picture.id)
            let expected = [
                "recipe": named.id, "notes": named.id, "budget": file.id, "a.com/p": link.id, "welcome": link.id,
                "example": link.id, "exit": picture.id,
            ]
            for (query, id) in expected {
                let found = try await store.clips(.all, kind: nil, matching: query, offset: 0, limit: 10)
                #expect(found.map(\.id) == [id], "\(query)")
            }
        }
    }

    @Test func hiddenTextIsNeverFound() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let clip = try await harness.save("correct horse", from: "Notes", isSecret: true)
            try await store.rename(clip.id, to: "Bank")
            _ = try await store.replaceText(clip.id, with: "correct battery")
            let queries = ["correct", "co", "battery", "bank", "ba", "notes"]
            for query in queries { #expect(try await harness.list(matching: query).isEmpty, "\(query)") }
            #expect(try await harness.list() == ["correct battery"])
            try await store.stopHiding(clip.id)
            for query in queries { #expect(try await harness.list(matching: query).count == 1, "\(query)") }
        }
    }

    @Test func deletedOrEditedTextIsNoLongerFound() async throws {
        try await Harness.run { harness in
            let first = try await harness.save("first words")
            let second = try await harness.save("second words")
            _ = try await harness.store.replaceText(first.id, with: "other")
            try await harness.store.delete([second.id])
            #expect(try await harness.list(matching: "words").isEmpty)
            #expect(try await harness.list(matching: "wo").isEmpty)
            #expect(try await harness.list(matching: "other") == ["other"])
        }
    }

    /// `optimizes`: as where SQLite can't erase from the index piece by piece. `others` are deleted with it: many
    /// at once are erased in another way than one.
    @Test(arguments: [false, true], [0, 100])
    func deletedTextIsNowhereInTheFile(optimizes: Bool, others: Int) async throws {
        try await Harness.run { harness in
            let store = harness.store
            if optimizes { try await store.eraseByOptimizingForTesting() }
            try await harness.save("something else")
            let deleted = try await harness.save("qxzjvk")
            let edited = try await harness.save("wqyxgf")
            for number in 0..<50 { try await harness.save("filler \(number)") }
            try await store.rename(deleted.id, to: "jzqwvx")
            var ids = [deleted.id]
            for number in 0..<others { ids.append(try await harness.save("other \(number)").id) }
            try harness.database().execute("PRAGMA wal_checkpoint(TRUNCATE)")
            let before = try Data(contentsOf: harness.file)
            #expect(before.range(of: Data("qxzjvk".utf8)) != nil)

            try await store.delete(ids)
            _ = try await store.replaceText(edited.id, with: "plain")
            // Nobody has to wait for a checkpoint: what is deleted is gone at once.
            for suffix in ["", "-wal"] {
                let bytes = try Data(contentsOf: URL(filePath: harness.file.path + suffix))
                for word in ["qxzjvk", "wqyxgf", "jzqwvx"] {
                    for start in 0...3 {
                        let piece = String(word.dropFirst(start).prefix(3))
                        #expect(bytes.range(of: Data(piece.utf8)) == nil, "\(piece) in \(suffix)")
                    }
                }
            }
            #expect(try await harness.list(matching: "filler").count == 50)
        }
    }
}
