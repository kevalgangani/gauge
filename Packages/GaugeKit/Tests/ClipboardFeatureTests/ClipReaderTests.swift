import AppKit
import CryptoKit
import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what becomes of a copy, on pasteboards of the tests' own.
@MainActor
@Suite struct ClipReaderTests {
    let front = ClipSource(bundleID: "com.example.front", name: "Front")

    /// What is read from a pasteboard with `items`, and what of them was asked for.
    func read(_ items: [NSPasteboardItem], rules: IgnoreRules = IgnoreRules()) -> ClipReader.Result {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects(items)
        return ClipReader().read(board, front: front, rules: rules)
    }

    func item(_ forms: [NSPasteboard.PasteboardType: Data]) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, data) in forms { item.setData(data, forType: type) }
        return item
    }

    func text(_ text: String) -> NSPasteboardItem { item([.string: Data(text.utf8)]) }

    func copied(_ result: ClipReader.Result) throws -> Copied {
        guard case .copied(let copied) = result else {
            Issue.record("Nothing was copied")
            throw CancellationError()
        }
        return copied
    }

    // MARK: Kinds

    @Test(arguments: [
        ("https://a.com/x?y=1", ClipKind.link), ("  https://a.com \n", .link), ("HTTP://a.com", .link),
        ("see https://a.com", .text), ("https://a.com https://b.com", .text), ("https://", .text),
        ("ftp://a.com", .text), ("#FFAA00", .color), ("#fa0", .color), ("#FFAA0080", .color), ("#12345", .text),
        ("#FFAA0G", .text), ("hello", .text),
    ])
    func aTextsKind(_ text: String, _ kind: ClipKind) throws {
        #expect(try copied(read([self.text(text)])).kind == kind)
    }

    @Test func aTextStaysAsItIsAndAnAddressLosesTheSpaceAroundIt() throws {
        #expect(try copied(read([text("  a \n")])).text == "  a \n")
        let link = try copied(read([text("  https://a.com \n")]))
        #expect(link.text == "https://a.com")
        // What goes back on the clipboard is what was there.
        #expect(link.forms == [ClipForm(type: "public.utf8-plain-text", data: Data("  https://a.com \n".utf8))])
    }

    @Test(arguments: [("#fa0", "#FFAA00"), (" #ffaa00\n", "#FFAA00"), ("#ffaa0080", "#FFAA0080")])
    func aColorIsWrittenOneWay(_ text: String, _ color: String) throws {
        #expect(try copied(read([self.text(text)])).text == color)
    }

    @Test func aColorFromAnAppIsAColor() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for (alpha, text) in [(1.0, "#FF8000"), (0.5, "#FF800080")] {
            board.clearContents()
            board.writeObjects([NSColor(srgbRed: 1, green: 128 / 255, blue: 0, alpha: alpha)])
            let color = try copied(ClipReader().read(board, front: front, rules: IgnoreRules()))
            #expect(color.kind == .color && color.text == text)
            #expect(color.forms.map(\.type) == [NSPasteboard.PasteboardType.color.rawValue])
        }
    }

    @Test func textWithAPictureIsText() throws {
        let copied = try copied(read([item([.string: Data("a".utf8), .tiff: Data([1])])]))
        #expect(copied.kind == .text)
        #expect(copied.forms.map(\.type) == ["public.utf8-plain-text"])
    }

    @Test func stylesAreKept() throws {
        let rtf = Data(#"{\rtf1 a}"#.utf8)
        let html = Data("<b>a</b>".utf8)
        let copied = try copied(read([item([.string: Data("a".utf8), .rtf: rtf, .html: html])]))
        #expect(
            copied.forms == [
                ClipForm(type: "public.utf8-plain-text", data: Data("a".utf8)),
                ClipForm(type: "public.rtf", data: rtf), ClipForm(type: "public.html", data: html),
            ])
    }

    @Test func aPictureIsKeptAsItCame() throws {
        let copied = try copied(read([item([.tiff: Data([1]), .png: Data([2])])]))
        #expect(copied.kind == .image && copied.text.isEmpty)
        #expect(copied.forms == [ClipForm(type: "public.png", data: Data([2]))])
    }

    @Test(arguments: ["public.heic", "public.jpeg", "public.tiff"])
    func aPictureOfAnyFormIsOne(_ type: String) throws {
        // As a browser copies it: the address it came from isn't plain text.
        let picture = item([.init(type): Data([1]), .html: Data("<img>".utf8)])
        #expect(try copied(read([picture])).forms == [ClipForm(type: type, data: Data([1]))])
    }

    @Test func anAddressWithoutTextIsALink() throws {
        let address = Data("https://a.com/x".utf8)
        let link = try copied(read([item([.URL: address])]))
        #expect(link.kind == .link && link.text == "https://a.com/x")
        #expect(
            link.forms == [
                ClipForm(type: "public.utf8-plain-text", data: address), ClipForm(type: "public.url", data: address),
            ])
        #expect(read([item([.URL: Data("ftp://a.com".utf8)])]) == .nothing)
        // A picture with the address it is from stays a picture, and a text a text.
        #expect(try copied(read([item([.URL: address, .png: Data([1])])])).kind == .image)
        #expect(try copied(read([item([.URL: address, .string: Data("a".utf8)])])).text == "a")
    }

    // MARK: Files

    private func withFolder(_ body: @MainActor (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gauge-clip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func file(_ url: URL) -> NSPasteboardItem {
        item([.fileURL: url.dataRepresentation, .string: Data(url.lastPathComponent.utf8), .tiff: Data([1])])
    }

    @Test func filesAreKeptByReference() throws {
        try withFolder { folder in
            let files = ["one.txt", "zwei ü.txt"].map { folder.appending(path: $0) }
            for file in files { try Data("secret inside".utf8).write(to: file) }
            let copied = try copied(read(files.map(file)))
            #expect(copied.kind == .files)
            #expect(copied.text == "one.txt\nzwei ü.txt")
            let found = try copied.forms.map { form in
                var isStale = false
                return try URL(resolvingBookmarkData: form.data, bookmarkDataIsStale: &isStale)
            }
            #expect(found.map { $0.resolvingSymlinksInPath() } == files.map { $0.resolvingSymlinksInPath() })
        }
    }

    @Test func aFileThatIsGoneIsLeftOut() throws {
        try withFolder { folder in
            let here = folder.appending(path: "here.txt")
            let gone = folder.appending(path: "gone.txt")
            try Data().write(to: here)
            #expect(try copied(read([file(gone), file(here)])).text == "here.txt")
            #expect(read([file(gone)]) == .nothing)
        }
    }

    /// "Copied again" goes by the digest, and the names alone would take one report for the other.
    @Test func filesOfTheSameNameInTwoFoldersAreTwoItems() throws {
        try withFolder { folder in
            let files = try ["a", "b"].map { name in
                let inside = folder.appending(path: name)
                try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
                let file = inside.appending(path: "report.pdf")
                try Data().write(to: file)
                return file
            }
            @MainActor func digest(_ files: [URL]) throws -> Data { try copied(read(files.map(file))).digest }
            #expect(try digest([files[0]]) != digest([files[1]]))
            #expect(try digest([files[0]]) == digest([files[0]]))
            // The same file by another way of writing its path.
            #expect(try digest([files[0]]) == digest([folder.appending(path: "b/../a/report.pdf")]))
            #expect(try digest(files) != digest(files.reversed()))
        }
    }

    // MARK: What is asked for

    @Test func severalTextsBecomeOne() throws {
        let copied = try copied(read([text("a"), text(""), text("b")]))
        #expect(copied.kind == .text && copied.text == "a\nb")
        #expect(copied.forms == [ClipForm(type: "public.utf8-plain-text", data: Data("a\nb".utf8))])
    }

    @Test func onlyWantedFormsAreAskedFor() throws {
        let provider = Provider()
        let item = text("a")
        item.setDataProvider(provider, forTypes: [.tiff, .init("com.example.private")])
        #expect(try copied(read([item])).text == "a")
        #expect(provider.asked.isEmpty)
    }

    @Test(arguments: ["", "   ", "\n\t"]) func blankTextIsNothing(_ text: String) {
        #expect(read([self.text(text)]) == .nothing)
    }

    @Test func anEmptyOrUnknownItemIsNothing() {
        #expect(read([]) == .nothing)
        #expect(read([item([.init("com.example.private"): Data([1])])]) == .nothing)
        #expect(read([item([.png: Data()])]) == .nothing)
    }

    // MARK: Where from

    @Test func theMarkedSourceWins() throws {
        #expect(try copied(read([text("a")])).source == front)

        let forms = [.string: Data("a".utf8), ClipReader.sourceType: Data("com.example.marked".utf8)]
        #expect(try copied(read([item(forms)])).source == ClipSource(bundleID: "com.example.marked"))
        #expect(read([item(forms)], rules: IgnoreRules(apps: ["com.example.marked"])) == .skipped)

        // The app in front has the name already.
        let same = item([.string: Data("a".utf8), ClipReader.sourceType: Data("com.example.front".utf8)])
        #expect(try copied(read([same])).source == front)
    }

    @Test(arguments: [" com.example.marked\n\0", "\0com.example.marked"])
    func theMarkedSourceIsTrimmed(_ id: String) throws {
        let marked = item([.string: Data("a".utf8), ClipReader.sourceType: Data(id.utf8)])
        #expect(try copied(read([marked])).source == ClipSource(bundleID: "com.example.marked"))
    }

    @Test(arguments: ["", " \n", "\0"]) func anEmptySourceIsNone(_ id: String) throws {
        let marked = item([.string: Data("a".utf8), ClipReader.sourceType: Data(id.utf8)])
        #expect(try copied(read([marked])).source == front)
    }

    /// Copy Text says the text is from Gauge, also when it was read off a password app.
    @Test func theAppInFrontCountsBesideTheMarkedOne() throws {
        let rules = IgnoreRules(apps: ["com.example.front"])
        let forms = [.string: Data("a".utf8), ClipReader.sourceType: Data("com.example.marked".utf8)]
        #expect(read([item(forms)], rules: rules) == .skipped)
        // Not when it came from another device.
        let remote = forms.merging([ClipReader.remoteType: Data()]) { first, _ in first }
        let withOthers = IgnoreRules(savesOtherDevices: true, apps: ["com.example.front"])
        #expect(try copied(read([item(remote)], rules: withOthers)).source.isOtherDevice)
        let withoutIt = IgnoreRules(savesOtherDevices: true, apps: ["com.example.marked"])
        #expect(read([item(remote)], rules: withoutIt) == .skipped)
    }

    /// The app in front here has nothing to do with it.
    @Test func whatCameFromAnotherDeviceSaysSo() throws {
        let remote = item([.string: Data("a".utf8), ClipReader.remoteType: Data()])
        let rules = IgnoreRules(savesOtherDevices: true)
        #expect(try copied(read([remote], rules: rules)).source == ClipSource(isOtherDevice: true))
    }

    // MARK: The value

    /// Saved, so neither may change.
    @Test func kindsAndDigestsStayTheSame() {
        #expect(ClipKind.allCases.map(\.rawValue) == ["text", "link", "image", "files", "color"])
        let form = ClipForm(type: "public.png", data: Data([1, 2]))
        let text = Copied(kind: .text, text: "a", forms: [form], source: front)
        #expect(text.digest == Data(SHA256.hash(data: Data("text\0a".utf8))))
        let image = Copied(kind: .image, text: "", forms: [form], source: front)
        let files = Copied(files: [(URL(filePath: "/a/b"), Data()), (URL(filePath: "/c"), Data())], source: front)
        #expect(files.digest == Data(SHA256.hash(data: Data("files\0/a/b\0/c".utf8))))
        #expect(image.digest == Data(SHA256.hash(data: Data("image\0".utf8) + [1, 2])))
    }
}
