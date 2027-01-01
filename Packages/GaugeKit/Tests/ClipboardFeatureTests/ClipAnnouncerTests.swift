import Testing

@testable import ClipboardFeature

/// Pins what those who look at the history hear of its changes.
@Suite struct ClipAnnouncerTests {
    private let preview = LinkPreview(state: .noImage, title: "A", site: "a.com", tries: 1)

    @Test func onlyPreviewsAreSaidToBeThose() async throws {
        try await StoreHarness.run { harness in
            let (store, first) = (harness.store, try await harness.save("https://a.com/1"))
            let second = try await harness.save("https://a.com/2")
            var changes = store.changes().makeAsyncIterator()
            try await store.setPreview(preview, image: nil, icon: nil, first.id)
            #expect(await changes.next() == .previews([first.id]))
            try await store.setPreview(preview, image: nil, icon: nil, second.id)
            try await store.setPreview(preview, image: nil, icon: nil, first.id)
            #expect(await changes.next() == .previews([first.id, second.id]))
            try await store.deletePreviews()
            #expect(await changes.next() == .previews([first.id, second.id]))
            try await store.setPinned(true, [first.id])
            #expect(await changes.next() == .any)
        }
    }

    /// Whichever came first.
    @Test(arguments: [0, 1, 2]) func aRealChangeWins(_ place: Int) async throws {
        try await StoreHarness.run { harness in
            let clip = try await harness.save("https://a.com/1")
            var changes = harness.store.changes().makeAsyncIterator()
            for turn in 0..<3 {
                if turn == place {
                    try await harness.save("new")
                } else {
                    try await harness.store.setPreview(preview, image: nil, icon: nil, clip.id)
                }
            }
            #expect(await changes.next() == .any)
        }
    }
}
