import CoreGraphics
import Foundation
import GaugeTestSupport
import Testing
import UniformTypeIdentifiers
import os

@testable import ClipboardFeature

/// What Quick Look leaves to the system's preview, and how it makes its pictures.
extension QuickLookTests {
    // MARK: Files

    /// The system's preview of these can fetch something from the network, and nobody agreed to that.
    @Test(arguments: [
        "a.webloc", "a.url", "a.inetloc", "a.html", "a.htm", "a.xhtml", "a.webarchive", "a.svg", "a.eml", "a.emlx",
        "a.m3u8", "a.mhtml",
    ]) func whatCanLoadFromTheNetworkIsntPreviewed(_ name: String) async throws {
        try await Clips.withFiles([name]) { files in
            let file = QuickLookFile(try #require(files.first))
            #expect(!file.isPreviewed && file.size == 1, "\(file.type)")
        }
    }

    /// macOS makes the preview of these within Gauge, and asks the user for the contacts.
    @Test(arguments: ["a.vcf", "a.VCF", "a.vcard", "a.abcdp"])
    func contactCardsArentPreviewed(_ name: String) async throws {
        try await Clips.withFiles([name]) { files in
            let file = QuickLookFile(try #require(files.first))
            #expect(!file.isPreviewed && file.size == 1, "\(file.type)")
        }
        #expect(!QuickLookFile.canPreview(.vCard, isHere: true) && !QuickLookFile.canPreview(.contact, isHere: true))
    }

    @Test(arguments: ["a.txt", "a.pdf", "a.png", "a.mov", "a.swift", "a.docx", "a.json"])
    func otherFilesArePreviewed(_ name: String) async throws {
        try await Clips.withFiles([name]) { files in
            let file = QuickLookFile(try #require(files.first))
            #expect(file.isPreviewed, "\(file.type)")
        }
    }

    @Test func aFolderAPackageAndAnAliasArentPreviewed() async throws {
        try await Clips.withFiles(["a.webloc", "b.txt"]) { files in
            let folder = try #require(files.first).deletingLastPathComponent()
            for name in ["Plans", "Notes.rtfd", "Made Up.app"] {
                let url = folder.appending(path: name, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                let file = QuickLookFile(url)
                #expect(!file.isPreviewed && file.size == nil)
            }
            // What the link leads to counts.
            let (web, text) = (folder.appending(path: "web.txt"), folder.appending(path: "text"))
            try FileManager.default.createSymbolicLink(at: web, withDestinationURL: files[0])
            try FileManager.default.createSymbolicLink(at: text, withDestinationURL: files[1])
            #expect(!QuickLookFile(web).isPreviewed && QuickLookFile(text).isPreviewed)
            let alias = folder.appending(path: "alias.txt")
            let data = try files[1].bookmarkData(options: .suitableForBookmarkFile)
            try URL.writeBookmarkData(data, to: alias)
            #expect(!QuickLookFile(alias).isPreviewed)
            #expect(!QuickLookFile(folder.appending(path: "gone.txt")).isPreviewed)
        }
    }

    /// What is only in the cloud or on another Mac would be fetched for it.
    @Test func whatIsntOnThisMacIsntPreviewed() {
        #expect(QuickLookFile.isHere(isLocal: true, flags: 0, download: nil))
        #expect(QuickLookFile.isHere(isLocal: true, flags: 0, download: .current))
        #expect(QuickLookFile.isHere(isLocal: true, flags: 0, download: .downloaded))
        #expect(!QuickLookFile.isHere(isLocal: false, flags: 0, download: nil))
        #expect(!QuickLookFile.isHere(isLocal: true, flags: UInt32(SF_DATALESS), download: nil))
        #expect(!QuickLookFile.isHere(isLocal: true, flags: 0, download: .notDownloaded))
        #expect(
            !QuickLookFile.canPreview(.plainText, isHere: false) && QuickLookFile.canPreview(.plainText, isHere: true))
    }

    // MARK: Pictures

    /// Holds up each picture that is made until its gate is open.
    private actor Slow {
        private(set) var asked: [Int64] = []
        private var isOpen = false
        let data: Data

        init(_ data: Data) { self.data = data }

        func read(_ id: Int64) async -> Data? {
            asked.append(id)
            while !isOpen, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
            return Task.isCancelled ? nil : data
        }

        func open() { isOpen = true }
    }

    /// Saves `count` pictures and opens the panel.
    private func open(_ count: Int, _ harness: PanelHarness) async throws {
        for index in 0..<count {
            harness.store.wait(1)
            _ = try await harness.store.store.save(StoreHarness.picture(UInt8(index)))
        }
        await harness.open()
        try #require(harness.model.clips.count == count)
    }

    /// The one that was left is read no more, and the next needn't wait for it.
    @Test func movingOnEndsTheReading() async throws {
        try await PanelHarness.run { harness async throws in
            try await open(3, harness)
            let slow = Slow(try PictureHelperTests.picture(40, 40))
            let look = QuickLook(model: harness.model, pictures: Thumbnails(most: 2) { await slow.read($0) })
            let ids = harness.model.clips.map(\.id)
            look.show(try #require(harness.model.clips.first))
            func asked(_ count: Int) async -> Bool {
                for _ in 0..<2_000 {
                    if await slow.asked.count >= count { return true }
                    try? await Task.sleep(for: .milliseconds(1))
                }
                return false
            }
            #expect(await asked(1))
            harness.model.move(1)
            #expect(await asked(2))
            harness.model.move(1)
            #expect(await asked(3))
            #expect(await slow.asked == ids)
            await slow.open()
            #expect(await waitUntil { if case .picture = look.content { true } else { false } })
            look.close()
        }
    }

    /// The cards' pictures and the large one aren't made at the same time, and the large one is next.
    @Test func itTakesTurnsWithTheCards() async throws {
        let data = try PictureHelperTests.picture(40, 40)
        let order = OSAllocatedUnfairLock(initialState: [String]())
        let (queue, gate) = (PictureQueue(), Gate())
        let cards = Thumbnails(queue: queue) { id in
            order.withLock { $0.append("card \(id)") }
            if id == 1 { await gate.wait() }
            return data
        }
        let large = Thumbnails(queue: queue, most: 2) { _ in
            order.withLock { $0.append("large") }
            return data
        }
        async let first = cards.picture(1, side: 20, scale: 1, date: .now)
        #expect(await waitUntil { gate.waiting == 1 })
        async let second = cards.picture(2, side: 20, scale: 1, date: .now)
        async let shown = large.picture(3, side: 900, scale: 2, date: .distantFuture)
        try await Task.sleep(for: .milliseconds(30))
        gate.open()
        let found = await [first, second, shown]
        #expect(!found.contains(nil) && order.withLock { $0 } == ["card 1", "large", "card 2"])
    }

    /// One takes up to 13 MB.
    @Test func atMostTwoLargePicturesAreKept() async throws {
        try await PictureHelperTests.inFolder("cat > /dev/null; cat picture") { folder in
            try folder.save(PictureHelperTests.picture(40, 40), "picture")
            let helper = PictureHelper(program: folder.program)
            let data = PictureHelperTests.webP
            let large = Thumbnails(helper: helper, most: 2, areLarge: true) { _ in data }
            for id in 1...3 { #expect(await large.picture(Int64(id), side: 900, scale: 2) != nil) }
            // The helper would push out the cards' pictures for them.
            #expect(await large.count == 2)
            #expect(await helper.count == 0)
            _ = await large.picture(3, side: 900, scale: 2)
            #expect(folder.starts == 3)
        }
    }

    /// The panel gives Quick Look the same turn and helper as the cards.
    @Test func thePanelSharesThem() async throws {
        try await PictureHelperTests.inFolder("cat > /dev/null; [ $2 = 1800 ] && cat large || cat small") { folder in
            try folder.save(PictureHelperTests.picture(40, 40), "large")
            try folder.save(PictureHelperTests.picture(1, 1), "small")
            let helper = PictureHelper(program: folder.program)
            try await WindowHarness.run(helper: helper) { harness async throws in
                let copied = Copied(
                    kind: .image, text: "",
                    forms: [ClipForm(type: "org.webmproject.webp", data: PictureHelperTests.webP)],
                    source: ClipSource())
                _ = try await harness.harness.store.store.save(copied, size: CGSize(width: 1_280, height: 1_130))
                try await harness.open()
                let look = harness.controller.quickLook
                look.show(try #require(harness.model.clips.first))
                #expect(
                    await waitUntil {
                        if case .picture(let picture) = look.content { picture.width == 40 } else { false }
                    })
                // The size above is the one that was found out when it was copied, and not that of the answer.
                let size = "\(1_280.formatted()) × \(1_130.formatted())"
                let content = try #require(harness.controller.quickLookWindow.panel.contentView)
                let found = try await HostedView.elements(in: content) { $0.contains { $0.spoken.contains(size) } }
                #expect(found.contains { $0.spoken.contains(size) })
                // Only that of the card.
                #expect(await helper.count <= 1)
            }
        }
    }
}
