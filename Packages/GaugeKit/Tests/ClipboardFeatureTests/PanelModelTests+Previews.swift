import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// A preview's title is searched too. One that arrives late changes its card, and not which cards are there.
extension PanelModelTests {
    private func setTitle(_ title: String?, of id: Int64, _ harness: PanelHarness) async throws {
        let preview = LinkPreview(state: title == nil ? .unreachable : .noImage, title: title, site: "a.com", tries: 1)
        try await harness.store.store.setPreview(preview, image: nil, icon: nil, id)
    }

    /// Waits until the card `text` shows `title`. The changes before that were followed by then.
    private func shows(_ title: String?, on text: String, _ harness: PanelHarness) async -> Bool {
        await waitUntil { harness.model.clips.first { $0.excerpt == text }?.preview?.title == title }
    }

    @Test func aTitleThatMatchesAddsNoCardToASearch() async throws {
        try await PanelHarness.run { harness async throws in
            let listed = try await harness.store.save("https://a.com/harbor")
            try await harness.store.save("harbor two")
            let other = try await harness.store.save("https://a.com/x")
            await harness.open()
            let model = harness.model
            model.search = "harbor"
            #expect(await waitUntil { harness.texts == ["harbor two", "https://a.com/harbor"] })
            try harness.select("https://a.com/harbor")
            try await setTitle("Harbor lights", of: other.id, harness)
            try await setTitle("New", of: listed.id, harness)
            #expect(await shows("New", on: "https://a.com/harbor", harness))
            #expect(harness.texts == ["harbor two", "https://a.com/harbor"])
            #expect(harness.selected == ["https://a.com/harbor"] && model.total == 2)
            // The next search finds it.
            model.search = "harbor "
            #expect(await waitUntil { harness.texts.first == "https://a.com/x" })
            #expect(harness.selected == ["https://a.com/x"] && model.total == 3)
        }
    }

    @Test func aTitleThatNoLongerMatchesTakesNoCardAway() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.store.save("harbor one")
            let link = try await harness.store.save("https://a.com/x")
            try await harness.store.save("harbor two")
            try await harness.store.save("no match")
            try await setTitle("Harbor", of: link.id, harness)
            await harness.open()
            harness.model.search = "harbor"
            let texts = ["harbor two", "https://a.com/x", "harbor one"]
            #expect(await waitUntil { harness.texts == texts })
            try harness.select("https://a.com/x")
            try await setTitle("Other", of: link.id, harness)
            #expect(await shows("Other", on: "https://a.com/x", harness))
            #expect(harness.texts == texts && harness.selected == ["https://a.com/x"])
            // All of them, as when the user turns previews off.
            try await harness.store.store.deletePreviews()
            #expect(await shows(nil, on: "https://a.com/x", harness))
            #expect(harness.texts == texts && harness.selected == ["https://a.com/x"])
            harness.model.didClose()
            await harness.open()
            harness.model.search = "harbor"
            #expect(await waitUntil { harness.texts == ["harbor two", "harbor one"] })
        }
    }

    @Test func aCopyThatComesWithAPreviewIsListed() async throws {
        try await PanelHarness.run { harness async throws in
            let link = try await harness.store.save("https://a.com/x")
            await harness.open()
            for number in 0..<20 {
                async let preview: Void = setTitle("T\(number)", of: link.id, harness)
                async let copy = harness.store.save("n\(number)")
                _ = try await (preview, copy)
            }
            #expect(await shows("T19", on: "https://a.com/x", harness))
            #expect(await waitUntil { harness.texts == (0..<20).reversed().map { "n\($0)" } + ["https://a.com/x"] })
        }
    }

    /// The next part begins where the list ends, though the store counts some of them no more.
    @Test func moreOfASearchLeavesNoGapAfterAPreview() async throws {
        try await PanelHarness.run { harness async throws in
            for number in 0..<120 { try await harness.store.save("harbor \(number)") }
            var links: [Int64] = []
            for number in 0..<10 { links.append(try await harness.store.save("https://a.com/\(number)").id) }
            for id in links { try await setTitle("Harbor", of: id, harness) }
            try await harness.store.save("no match")
            await harness.open()
            let model = harness.model
            model.search = "harbor"
            #expect(await waitUntil { model.total == 130 && model.clips.count == 100 })
            for id in links { try await setTitle("Other", of: id, harness) }
            #expect(await shows("Other", on: "https://a.com/9", harness))
            await model.loadMore()
            #expect(harness.texts.count == 130 && Set(harness.texts).count == 130)
        }
    }

    /// Titles that arrive after the first part is there, of links among its items and after them: some match from then
    /// on, others no longer.
    @Test(arguments: [(0, 0), (1, 0), (5, 0), (0, 1), (0, 5), (1, 1), (5, 5)])
    func aLongSearchIsListedToItsEnd(_ new: Int, _ gone: Int) async throws {
        try await PanelHarness.run { harness async throws in
            var new = (0..<new).map { "https://new.com/\($0)" }
            var gone = (0..<gone).map { "https://a.com/\($0)" }
            var ids: [String: Int64] = [:]
            // From the front on: one among the first 34 items, one among the next, and so on, of both kinds in turn.
            let links = (0..<5).flatMap { place in [new, gone].compactMap { $0.dropFirst(place).first } }
            for number in (0..<350).reversed() {
                try await harness.store.save("harbor \(number)")
                guard number % 34 == 16, number / 34 < links.count else { continue }
                ids[links[number / 34]] = try await harness.store.save(links[number / 34]).id
            }
            for link in gone { try await setTitle("Harbor", of: try #require(ids[link]), harness) }
            try await harness.store.save("no match")
            await harness.open()
            let model = harness.model
            model.search = "harbor"
            #expect(await waitUntil { model.clips.count == 100 && model.total == 350 + gone.count })
            let first = harness.texts
            for link in new { try await setTitle("Harbor", of: try #require(ids[link]), harness) }
            for link in gone { try await setTitle("Other", of: try #require(ids[link]), harness) }
            gone.removeAll { !first.contains($0) }
            // The panel has followed them, unless it has none of them.
            for link in gone { #expect(await shows("Other", on: link, harness)) }
            try await Task.sleep(for: .milliseconds(50))
            var count = 0
            while model.clips.count > count {
                count = model.clips.count
                await model.loadMore()
            }
            let texts = harness.texts
            #expect(Set(texts).count == texts.count && model.total == texts.count)
            #expect(texts.filter { $0.hasPrefix("harbor") } == (0..<350).map { "harbor \($0)" })
            // Those that were listed stay, and of the new ones those that come after them are there.
            #expect(texts.starts(with: first))
            new.removeAll { !texts.contains($0) }
            #expect(texts.count == 350 + gone.count + new.count)
            let places = model.clips.map(\.id)
            #expect(places == places.sorted(by: >))
        }
    }

    /// What is hidden stays so.
    @Test func aHiddenCardShowsNoTitle() async throws {
        try await PanelHarness.run { harness async throws in
            let secret = try await harness.store.save("https://a.com/x", isSecret: true)
            let link = try await harness.store.save("https://a.com/y")
            await harness.open()
            try await setTitle("Secret", of: secret.id, harness)
            try await setTitle("Shown", of: link.id, harness)
            #expect(await shows("Shown", on: "https://a.com/y", harness))
            #expect(harness.model.clips.last?.preview == nil)
        }
    }
}
