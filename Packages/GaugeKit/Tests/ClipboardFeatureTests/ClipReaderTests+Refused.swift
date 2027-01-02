import AppKit
import Foundation
import Testing

@testable import ClipboardFeature

/// What isn't saved, and isn't read either where that can be told before.
extension ClipReaderTests {
    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"])
    func aPrivateItemIsNeverAskedForItsText(_ type: String) throws {
        let provider = Provider()
        func marked() -> NSPasteboardItem {
            let item = item([.init(type): Data()])
            item.setDataProvider(provider, forTypes: [.string, ClipReader.sourceType])
            return item
        }
        // The mark counts wherever it is.
        #expect(read([text("a"), marked()]) == .skipped)
        #expect(provider.asked.isEmpty)
        // Allowed, it is asked, so the provider does notice.
        #expect(try copied(read([marked()], rules: IgnoreRules(skipsPrivate: false))).text == "private")
        #expect(Set(provider.asked) == [.string, ClipReader.sourceType])
    }

    /// It may be fetched from the other device only when someone asks for it. So not even where it is from is asked.
    @Test func whatCameFromAnotherDeviceIsReadOnlyIfTheUserWantsThat() throws {
        let provider = Provider()
        func remote() -> NSPasteboardItem {
            let item = item([ClipReader.remoteType: Data()])
            item.setDataProvider(provider, forTypes: [.string, ClipReader.sourceType])
            return item
        }
        let rules = IgnoreRules(skipsPrivate: false)
        #expect(read([text("a"), remote()], rules: rules) == .skipped)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([remote()])
        #expect(ClipReader().source(on: board, front: front, rules: rules) == nil)
        #expect(!ClipReader().readOneForm(of: board, front: front, rules: rules))
        #expect(provider.asked.isEmpty)
        let wanted = IgnoreRules(savesOtherDevices: true)
        #expect(try copied(read([remote()], rules: wanted)).source.isOtherDevice)
        #expect(Set(provider.asked) == [.string, ClipReader.sourceType])
    }

    /// Apps put the mark beside the text a moment later, and the pasteboard doesn't count that as a change.
    @Test(arguments: [
        "io.github.keval6706.gauge.clipboard", "org.nspasteboard.ConcealedType", "com.example.unknown",
    ])
    func aMarkThatComesWhileTheTextIsReadCounts(_ type: String) {
        let mark = NSPasteboard.PasteboardType(type)
        for isOnAnotherItem in [false, true] {
            let provider = Provider { board in
                if isOnAnotherItem {
                    let other = NSPasteboardItem()
                    other.setData(Data(), forType: mark)
                    board.writeObjects([other])
                } else {
                    board.setData(Data(), forType: mark)
                }
            }
            let item = NSPasteboardItem()
            item.setDataProvider(provider, forTypes: [.string])
            let isSkipped = read([item]) == .skipped
            #expect(isSkipped == (type != "com.example.unknown"))
            #expect(provider.asked == [.string])
        }
    }

    @Test func aSourceThatComesWhileTheTextIsReadCounts() {
        let item = NSPasteboardItem()
        let provider = Provider { $0.setString("com.example.marked", forType: ClipReader.sourceType) }
        item.setDataProvider(provider, forTypes: [.string])
        #expect(read([item], rules: IgnoreRules(apps: ["com.example.marked"])) == .skipped)
    }

    /// Right before it is saved, the marks are looked at once more, and only they.
    @Test(arguments: [
        "io.github.keval6706.gauge.clipboard", "org.nspasteboard.ConcealedType", "org.nspasteboard.source",
    ])
    func aMarkThatComesAfterTheReadingCounts(_ type: String) throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let provider = Provider()
        let item = NSPasteboardItem()
        item.setDataProvider(provider, forTypes: [.string])
        board.clearContents()
        board.writeObjects([item])
        let rules = IgnoreRules(apps: ["com.example.marked"])
        #expect(ClipReader().source(on: board, front: front, rules: rules) == front)
        board.setData(Data("com.example.marked".utf8), forType: .init(type))
        #expect(ClipReader().source(on: board, front: front, rules: rules) == nil)
        let listed = IgnoreRules(apps: ["com.example.front"])
        #expect(ClipReader().source(on: board, front: front, rules: listed) == nil)
        #expect(provider.asked.isEmpty)
    }

    /// macOS may ask for each form that is read, so the first reading takes one.
    @Test func oneFormIsReadForTheQuestion() {
        let cases: [([NSPasteboard.PasteboardType], [NSPasteboard.PasteboardType])] = [
            ([.html, .string, .rtf, ClipReader.sourceType], [.string]), ([.tiff, .png], [.png]), ([.URL], [.URL]),
            ([.init("com.example.unknown")], []), ([.string, .init("org.nspasteboard.ConcealedType")], []), ([], []),
        ]
        for (types, asked) in cases {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let provider = Provider()
            let item = NSPasteboardItem()
            item.setDataProvider(provider, forTypes: types)
            board.clearContents()
            if !types.isEmpty { board.writeObjects([item]) }
            let hasRead = ClipReader().readOneForm(of: board, front: front, rules: IgnoreRules())
            #expect(provider.asked == asked && hasRead == !asked.isEmpty)
            let listed = IgnoreRules(apps: ["com.example.front"])
            #expect(!ClipReader().readOneForm(of: board, front: front, rules: listed))
        }
    }

    /// Whether the first had a mark can't be seen any more. The next look reads the second.
    @Test func whatIsReplacedWhileItIsReadIsSkipped() {
        let item = text("old")
        let provider = Provider {
            $0.clearContents()
            $0.setString("new", forType: .string)
        }
        item.setDataProvider(provider, forTypes: [.html])
        #expect(read([item]) == .skipped)
        #expect(provider.asked == [.html])
    }

    @Test func ownItemsAreSkipped() {
        let own = item([.string: Data("a".utf8), ClipReader.ownType: Data()])
        #expect(read([own], rules: IgnoreRules(skipsPrivate: false)) == .skipped)
    }

    @Test func tooLargeIsSkipped() throws {
        #expect(read([item([.png: Data(count: 50_000_001)])]) == .skipped)
        #expect(try copied(read([item([.png: Data(count: 50_000_000)])])).byteCount == 50_000_000)
    }

    /// Nothing more is asked for, joined or hashed once it is too much.
    @Test func whatIsTooLargeIsReadNoFurther() {
        let provider = Provider()
        let large = item([.string: Data(repeating: 0x61, count: 50_000_001)])
        large.setDataProvider(provider, forTypes: [.html])
        let next = NSPasteboardItem()
        next.setDataProvider(provider, forTypes: [.string])
        #expect(read([large, next]) == .skipped)
        #expect(provider.asked.isEmpty)
        let half = Data(repeating: 0x61, count: 25_000_001)
        #expect(read([item([.string: half]), item([.string: half])]) == .skipped)
        #expect(read([item([.string: half, .html: half])]) == .skipped)
    }

    /// Whatever it is, all of it together counts.
    @Test func theLimitIsForEveryKind() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString).txt")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let kinds: [[any NSPasteboardWriting]] = [
            [file as NSURL, file as NSURL], [NSColor.red], [text("hello")], [text("hel"), text("lo")],
            [item([.png: Data(count: 20)])], [item([.URL: Data("https://a.com".utf8)])],
        ]
        for objects in kinds {
            board.clearContents()
            board.writeObjects(objects)
            let size = try copied(ClipReader().read(board, front: front, rules: IgnoreRules())).byteCount
            let exact = ClipReader(limit: size).read(board, front: front, rules: IgnoreRules())
            #expect(try copied(exact).byteCount == size)
            #expect(ClipReader(limit: size - 1).read(board, front: front, rules: IgnoreRules()) == .skipped)
        }
    }

    @Test func secretsCopiedTogetherAreMarked() throws {
        #expect(try copied(read([text("xK9mQ2vL8pR4"), text("T7#kLp9!vQ2z")])).isSecret)
        #expect(try !copied(read([text("a"), text("b")])).isSecret)
    }

    @Test func theRulesApplyToWhatWasRead() throws {
        #expect(read([text("My Word")], rules: IgnoreRules(words: ["word"])) == .skipped)
        #expect(try copied(read([text("xK9mQ2vL8pR4")])).isSecret)
    }
}

/// Notes what it is asked for.
final class Provider: NSObject, NSPasteboardItemDataProvider {
    private(set) var asked: [NSPasteboard.PasteboardType] = []
    private let meanwhile: (NSPasteboard) -> Void

    /// `meanwhile` happens while it is asked.
    init(meanwhile: @escaping (NSPasteboard) -> Void = { _ in }) { self.meanwhile = meanwhile }

    func pasteboard(
        _ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
    ) {
        // Letting go of the pasteboard asks for everything, after the reading.
        guard let pasteboard else { return }
        asked.append(type)
        item.setData(Data("private".utf8), forType: type)
        meanwhile(pasteboard)
    }
}
