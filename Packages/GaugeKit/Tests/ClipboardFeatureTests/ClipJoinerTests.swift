import AppKit
import Testing

@testable import ClipboardFeature

/// Pins what goes on the clipboard for one item and for several.
@Suite struct ClipJoinerTests {
    private func join(
        _ clips: [Copied], plainText: Bool = false, separator: Separator = .newLine, removesTracking: Bool = true
    ) -> ClipJoiner.Result {
        ClipJoiner.join(clips, plainText: plainText, separator: separator, removesTracking: removesTracking)
    }

    private func text(_ text: String) -> ClipJoiner.Result { .one([Clips.form(.string, text)], []) }

    private func names(_ result: ClipJoiner.Result) -> [String]? {
        guard case .one(let forms, let urls) = result, forms.isEmpty else { return nil }
        return urls.map(\.lastPathComponent)
    }

    // MARK: Forms

    @Test(arguments: zip(Separator.allCases, ["a\nb", "a b", "a, b", "ab"]))
    func joinsTexts(_ separator: Separator, _ text: String) {
        #expect(join([Clips.text("a"), Clips.text("b", [.rtf: "{}"])], separator: separator) == self.text(text))
    }

    @Test func oneItemKeepsItsForms() {
        let styled = Clips.text("a", [.rtf: "{\\rtf1 a}", .html: "<b>a</b>"])
        #expect(join([styled]) == .one(styled.forms, []))
        let picture = StoreHarness.picture()
        #expect(join([picture]) == .one(picture.forms, []))
        let color = Clips.text(" #fa0", [.color: "color"])
        #expect(join([color]) == .one(color.forms, []))
    }

    @Test func plainTextHasOnlyText() {
        #expect(join([Clips.text(" a\n", [.rtf: "{}", .html: "<b>a</b>"])], plainText: true) == text(" a\n"))
        #expect(
            join([Clips.text(" https://a.com ", [.URL: "https://a.com"])], plainText: true) == text("https://a.com"))
        #expect(join([Clips.text("#fa0", [.color: "color"])], plainText: true) == text("#FFAA00"))
    }

    @Test func aPictureStaysOneAsPlainText() {
        let picture = StoreHarness.picture()
        #expect(join([picture], plainText: true) == .one(picture.forms, []))
    }

    @Test func linksAndColorsAreJoinedWithTexts() {
        let clips = [Clips.text("a"), Clips.text(" https://a.com\n"), Clips.text("#fa0")]
        #expect(join(clips, separator: .space) == text("a https://a.com #FFAA00"))
    }

    // MARK: Files

    @Test func filesStayFiles() async throws {
        try await Clips.withFiles(["a.txt", "b.txt", "c.txt"]) { files in
            let clips = [try Clips.files([files[0], files[1]]), try Clips.files([files[2]])]
            #expect(names(join(clips)) == ["a.txt", "b.txt", "c.txt"])
            #expect(join(clips, plainText: true, separator: .comma) == text("a.txt, b.txt, c.txt"))
        }
    }

    @Test func filesThatAreGoneAreLeftOut() async throws {
        try await Clips.withFiles(["a.txt", "b.txt"]) { files in
            let (both, second) = (try Clips.files(files), try Clips.files([files[1]]))
            try FileManager.default.removeItem(at: files[1])
            #expect(names(join([both])) == ["a.txt"])
            #expect(names(join([second, both])) == ["a.txt"])
            #expect(join([second]) == .one([], []))
            #expect(join([both], plainText: true) == text("a.txt"))
            #expect(join([second], plainText: true) == .one([], []))
            // Nothing stands between the others for it.
            #expect(join([Clips.text("x"), second, Clips.text("y")], plainText: true) == text("x\ny"))
            #expect(join([Clips.text("x"), second, Clips.text("y")]) == text("x\ny"))
        }
    }

    /// A bookmark finds a file again where it was moved to.
    @Test func aFileThatWasRenamedIsFound() async throws {
        try await Clips.withFiles(["a.txt"]) { files in
            let clip = try Clips.files(files)
            let moved = files[0].deletingLastPathComponent().appending(path: "moved.txt")
            try FileManager.default.moveItem(at: files[0], to: moved)
            #expect(names(join([clip])) == ["moved.txt"])
        }
    }

    // MARK: Mixes

    @Test func aMixIsOneByOne() async throws {
        let picture = StoreHarness.picture()
        #expect(join([Clips.text("a"), picture]) == .oneByOne)
        #expect(join([picture, StoreHarness.picture(2)]) == .oneByOne)
        #expect(join([Clips.text("a"), picture], plainText: true) == .oneByOne)
        try await Clips.withFiles(["a.txt"]) { files in
            let file = try Clips.files(files)
            #expect(join([Clips.text("a"), file]) == .oneByOne)
            #expect(join([file, picture]) == .oneByOne)
            #expect(join([Clips.text("a"), file], plainText: true) == text("a\na.txt"))
        }
    }

    @Test func nothingIsNothing() {
        #expect(join([]) == .one([], []))
    }

    // MARK: Tracking

    @Test func aLinkLosesTheTracking() {
        let long = "https://a.com/?id=1&utm_source=x"
        let short = "https://a.com/?id=1"
        let link = Clips.text(" \(long)\n", [.URL: long])
        #expect(join([link]) == .one([Clips.form(.string, " \(short)\n"), Clips.form(.URL, short)], []))
        #expect(join([link], plainText: true) == text(short))
        #expect(join([link, Clips.text("b")]) == text("\(short)\nb"))
        #expect(join([link], removesTracking: false) == .one(link.forms, []))
        #expect(join([link], plainText: true, removesTracking: false) == text(long))
    }

    /// The address as its own form can be written in another way than the text.
    @Test func anAddressWrittenInAnotherWayIsCleanedToo() {
        let link = Clips.text("https://A.com?utm_source=x", [.URL: "https://a.com/?utm_source=x"])
        #expect(
            join([link]) == .one([Clips.form(.string, "https://A.com"), Clips.form(.URL, "https://a.com/")], []))
    }

    /// Nothing is edited in there, so nothing in there breaks.
    @Test(arguments: [
        ("https://a.com/?utm_source=x", "https://a.com/?utm_source=x&amp;id=5"),
        ("https://a.com/?utm_source=x", "https://a.com/?utm_source=xyz"),
        ("https://a.com/", "https://a.com/?utm_source=x"),
        ("https://a.com/?gclid=1", "https://a.com/?gclid=1&amp;fbclid=9"),
    ])
    func stylesWithTrackingAreLeftOut(_ address: String, _ target: String) {
        let html = "<a href=\"\(target)\">\(address)</a>"
        let rtf = "{\\rtf1 {\\field{\\*\\fldinst HYPERLINK \"\(target)\"}{\\fldrslt \(address)}}}"
        let link = Clips.text(address, [.html: html, .rtf: rtf])
        #expect(join([link]) == text(LinkCleaner.cleaned(address)))
        #expect(join([link], removesTracking: false) == .one(link.forms, []))
    }

    @Test func stylesWithoutTrackingStayAsTheyAre() {
        let html = Clips.form(.html, "<a href=\"https://b.com/?id=5&amp;q=1\">https://a.com/</a>")
        let link = Clips.text(
            "https://a.com/?utm_source=x", [.html: "<a href=\"https://b.com/?id=5&amp;q=1\">https://a.com/</a>"])
        #expect(join([link]) == .one([Clips.form(.string, "https://a.com/"), html], []))
    }

    @Test func aTextWithLinksInItStaysAsItIs() {
        let clip = Clips.text("see https://a.com/?utm_source=x", [.html: "<a href=\"https://a.com/?gclid=1\">A</a>"])
        #expect(join([clip]) == .one(clip.forms, []))
        #expect(join([clip], plainText: true) == text("see https://a.com/?utm_source=x"))
    }
}
