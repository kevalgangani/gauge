import Foundation
import Testing

@testable import ClipboardFeature

/// Measures the store with a long history. Run by hand with GAUGE_TIMING=1: a busy Mac would fail it for nothing.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GAUGE_TIMING"] != nil))
struct ClipStoreTimingTests {
    typealias Harness = StoreHarness

    /// The middle of 21 runs in milliseconds, after one that isn't counted.
    private func time(_ name: String, _ body: () async throws -> Void) async throws -> Double {
        try await body()
        var times: [Double] = []
        for _ in 0..<21 {
            let start = ContinuousClock.now
            try await body()
            times.append((ContinuousClock.now - start) / .milliseconds(1))
        }
        times.sort()
        print("\(name): \(times[10]) ms, at most \(times[20]) ms")
        return times[10]
    }

    /// About 600 characters of made-up words, other ones for each number.
    private func text(_ number: Int, words: Int = 100) -> String {
        var random = UInt64(number) &* 6_364_136_223_846_793_005 &+ 1
        return (0..<words).map { _ in
            (0..<5).map { _ in
                random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return String(UnicodeScalar(UInt8(97 + (random >> 33) % 26)))
            }.joined()
        }.joined(separator: " ")
    }

    @Test func aLongHistoryIsFast() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let start = ContinuousClock.now
            for number in 0..<10_000 { try await harness.save("common \(number) " + text(number)) }
            print("saving 10,000: \(ContinuousClock.now - start)")
            func list(_ query: String) async throws {
                let found = try await store.clips(.all, kind: nil, matching: query, offset: 0, limit: 100)
                #expect(query == "qxz" ? !found.isEmpty : found.count == 100)
            }
            #expect(try await store.count(.all, kind: nil, matching: "com") == 10_000)
            #expect(try await time("the first 100") { try await list("") } < 20)
            #expect(try await time("three letters in few") { try await list("qxz") } < 50)
            #expect(try await time("three letters in all") { try await list("com") } < 50)
            _ = try await time("two letters") { try await list("qx") }
            _ = try await time("counting") { _ = try await store.count(.all, kind: nil, matching: "com") }
            let again = ClipStore(directory: harness.directory)
            let opening = ContinuousClock.now
            try await again.open()
            print("opening: \(ContinuousClock.now - opening)")
            let size = try FileManager.default.attributesOfItem(atPath: harness.file.path)[.size] ?? 0
            try await store.delete([1])
            let rewriting = ContinuousClock.now
            try await store.clean(keepsFor: nil, limit: .max)
            print("rewriting \(size) bytes: \(ContinuousClock.now - rewriting)")
            try harness.damage("search_data")
            let repairing = ContinuousClock.now
            // The first store isn't used from here on: its file is another one now.
            let repaired = try await harness.reopened()
            print("making the index anew: \(ContinuousClock.now - repairing)")
            let clearing = ContinuousClock.now
            try await repaired.clear()
            print("clearing: \(ContinuousClock.now - clearing)")
        }
    }

    /// The store does nothing else meanwhile. `words`: how long each text is.
    @Test(.serialized, arguments: [(10_000, 15), (10_000, 840), (100, 84_000)])
    func aRewriteIsShort(items: Int, words: Int) async throws {
        try await Harness.run { harness in
            var size = 0
            for number in 0..<items {
                let text = text(number, words: words)
                size += text.utf8.count
                try await harness.save(text)
            }
            try await harness.store.delete([1])
            let start = ContinuousClock.now
            try await harness.store.clean(keepsFor: nil, limit: .max)
            let time = ContinuousClock.now - start
            #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == nil)
            let file = try FileManager.default.attributesOfItem(atPath: harness.file.path)[.size] as? Int ?? 0
            print("rewriting \(items) items, \(size) bytes of text, file of \(file) bytes: \(time)")
        }
    }

    /// How long a list waits when it stops a rewrite at different times.
    @Test(.serialized, arguments: [(10_000, 100), (10_000, 840)])
    func aRewriteStopsSoon(items: Int, words: Int) async throws {
        try await Harness.run { harness in
            let store = harness.store
            for number in 0..<items { try await harness.save(text(number, words: words)) }
            try await store.delete([1])
            let start = ContinuousClock.now
            try await store.clean(keepsFor: nil, limit: .max)
            let whole = ContinuousClock.now - start
            print("rewriting \(items) items of \(words) words: \(whole)")
            var waits: [Double] = []
            for step in 0..<20 {
                harness.wait(3_600)
                try await store.delete([Int64(step + 2)])
                let cleaning = Task { try await store.clean(keepsFor: nil, limit: .max) }
                try await Task.sleep(for: whole * (Double(step) + 0.5) / 20)
                let asked = ContinuousClock.now
                store.interruptCleaning()
                #expect(try await store.clips(.all, kind: nil, matching: "", offset: 0, limit: 100).count == 100)
                waits.append((ContinuousClock.now - asked) / .milliseconds(1))
                try await cleaning.value
            }
            print("waiting: \(waits.map { Int($0.rounded()) }) ms")
            // Only SQLite's last step, the copy back into the file, can't be stopped.
            #expect(waits.sorted()[15] < 100)
        }
    }

    @Test func aLongTextIsSavedSoon() async throws {
        try await Harness.run { harness in
            for megabytes in [1, 5, 48] {
                let text = text(megabytes, words: megabytes * 166_667)
                let start = ContinuousClock.now
                let clip = try await harness.save(text)
                print("saving \(megabytes) MB: \(ContinuousClock.now - start)")
                let renaming = ContinuousClock.now
                try await harness.store.rename(clip.id, to: "name")
                print("renaming it: \(ContinuousClock.now - renaming)")
                let editing = ContinuousClock.now
                _ = try await harness.store.replaceText(clip.id, with: text + "!")
                print("editing it: \(ContinuousClock.now - editing)")
                let deleting = ContinuousClock.now
                try await harness.store.delete([clip.id])
                print("deleting it: \(ContinuousClock.now - deleting)")
                let hindi = String(repeating: "बहुत अच्छा ", count: megabytes * 1_000_000 / 29)
                let other = ContinuousClock.now
                try await harness.save(hindi)
                print("saving \(megabytes) MB of Hindi: \(ContinuousClock.now - other)")
            }
        }
    }
}
