import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what is read out of a page. All pages are made up.
@Suite struct PageTagsTests {
    private static let address = "https://a.com/news/one?x=1"

    private func read(_ data: Data, type: String? = nil, page: String = address) throws -> PageTags {
        PageTags(html: data, contentType: type, page: try #require(URL(string: page)))
    }

    private func read(_ html: String, page: String = address) throws -> PageTags {
        try read(Data(html.utf8), page: page)
    }

    private func images(_ html: String) throws -> [String] { try read(html).images.map(\.absoluteString) }
    private func icons(_ html: String) throws -> [String] { try read(html).icons.map(\.absoluteString) }

    // MARK: Writing

    @Test(arguments: [
        #"<meta property="og:title" content="A b">"#, #"<meta content="A b" property="og:title">"#,
        "<meta property='og:title' content='A b'/>", "<meta property=og:title content='A b'>",
        "<META\n PROPERTY = \"OG:Title\"\tCONTENT = \"A b\" >", #"<meta name="og:title" content="A b">"#,
        #"<meta data-x="1" class property="og:title" id=x content="A b" content="Second">"#,
        #"<meta property="og:title"content="A b">"#, #"<meta/property="og:title"/content="A b"/>"#,
        "<title>A b</title>", "<TITLE lang=en>A b</TITLE >", "<title>\n  A\r\n\tb \n</title>",
        "<title>A&nbsp;b</title>",
        "<title>A&#32;b</title>", "<title>A\u{2028}b\0</title>", "<title>\u{202E}A b\u{202C}</title>",
        "<title></title><title>A b</title>", "<p title='<title>no</title>'><title>A b</title>",
        "1 < 2 <> </> <title>A b</title>", "<!doctype html><?xml x?></3><title>A b</title>",
    ])
    func readsATitle(_ html: String) throws {
        #expect(try read(html).title == "A b")
    }

    @Test(arguments: [
        ("a &amp; b", "a & b"), ("it&#39;s", "it's"), ("it&#x27;s", "it's"), ("it&#X27;s", "it's"), ("&#39s", "'s"),
        ("&lt;b&gt; &quot;x&quot;", "<b> \"x\""), ("&amp;lt;", "&lt;"), ("caf&eacute; &Uuml;ber", "café Über"),
        ("&#8217;&#146;&rsquo;", "\u{2019}\u{2019}\u{2019}"), ("&#x1F600;", "\u{1F600}"),
        ("&unknown; & &; &", "&unknown; & &; &"),
        ("&#0;&#xD800;&#x110000;&#99999999999999999999;", "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}"), ("&#; &#x;", "&#; &#x;"),
        ("&#10;a&#13;&#10;b", "a b"), ("<b>x</b>", "<b>x</b>"), ("a <!-- b -->", "a <!-- b -->"),
    ])
    func readsCharacterReferences(_ html: String, _ expected: String) throws {
        #expect(try read("<title>\(html)</title>").title == expected)
        #expect(try read("<meta property='og:title' content=\"\(html.replacing("\"", with: ""))\">").title == expected)
    }

    @Test(arguments: [
        ("//cdn.a.com/x.png", "https://cdn.a.com/x.png"), ("/x.png", "https://a.com/x.png"),
        ("x.png", "https://a.com/news/x.png"), ("../x.png?a=1&amp;b=2", "https://a.com/x.png?a=1&b=2"),
        ("http://b.com/x.png", "http://b.com/x.png"), (" /x y.png\n", "https://a.com/x%20y.png"),
        ("/x?a=1&copy=2", "https://a.com/x?a=1&copy=2"),
    ])
    func readsAddresses(_ content: String, _ expected: String) throws {
        #expect(try images("<meta property='og:image' content='\(content)'>") == [expected])
        #expect(try icons("<link rel=icon href='\(content)'>") == [expected, "https://a.com/favicon.ico"])
    }

    @Test(arguments: [
        "javascript:alert(1)", "data:image/png;base64,AAAA", "file:///etc/hosts", "ftp://a.com/x", "http:///x",
        "https:x",
        "", " ", "http://[bad", "blob:https://a.com/1",
    ])
    func leavesOutOtherAddresses(_ content: String) throws {
        #expect(try images("<meta property='og:image' content='\(content)'>").isEmpty)
        #expect(try icons("<link rel=icon href='\(content)'>") == ["https://a.com/favicon.ico"])
    }

    @Test func addressesStartAtTheBase() throws {
        let page = "<base target=x><base href='//b.com/c/'><base href='/d/'><meta property=og:image content=x.png>"
        #expect(try images(page) == ["https://b.com/c/x.png"])
        #expect(try icons(page) == ["https://a.com/favicon.ico"])
        #expect(try images("<base href='data:x'><meta property=og:image content=/x>") == ["https://a.com/x"])
    }

    // MARK: Order

    @Test func titlesComeInOrder() throws {
        let page = "<title>Third</title><meta name=twitter:title content=Second>"
        #expect(try read(page).title == "Second")
        #expect(try read(page + "<meta property=og:title content=First>").title == "First")
        #expect(try read(page + "<meta property=og:title content=' '>").title == "Second")
        #expect(try read("<title>Third</title><meta name=description content=No>").title == "Third")
    }

    @Test func imagesComeInOrder() throws {
        let page = """
            <meta name=twitter:image content=/4><meta property=og:image content=/2><meta property=og:image content=/3>
            <meta property=og:image:width content=9><meta property=og:image:secure_url content=/1>
            <meta property=og:image:secure_url content=/2>
            """
        #expect(try images(page) == ["/1", "/2", "/3", "/4"].map { "https://a.com" + $0 })
    }

    @Test func iconsComeInOrder() throws {
        let page = """
            <link rel="shortcut ICON" href=/2><link rel=stylesheet href=/no><link rel=mask-icon href=/no>
            <link rel=apple-touch-icon href=/1><link rel=icon><link href=/no>
            """
        #expect(try icons(page) == ["/1", "/2", "/favicon.ico"].map { "https://a.com" + $0 })
        #expect(try icons("<link rel=icon href=/favicon.ico>") == ["https://a.com/favicon.ico"])
    }

    @Test func aPageWithoutTagsHasItsSitesIcon() throws {
        for html in ["", "Hello", "<html><head></head><body></body></html>"] {
            let tags = try read(html)
            #expect(tags.title == nil && tags.images.isEmpty)
            #expect(tags.icons.map(\.absoluteString) == ["https://a.com/favicon.ico"])
        }
        #expect(try read("", page: "file:///x/y.html").icons.isEmpty)
    }

    @Test func keepsTheFirstFew() throws {
        let page = (0..<500).map {
            "<meta property=og:image content=/i\($0)><meta name=twitter:image content=/t\($0)>"
                + "<link rel=icon href=/c\($0)>"
        }.joined()
        let tags = try read(page)
        #expect(tags.images.map(\.path) == (0..<PageTags.most).map { "/i\($0)" })
        #expect(tags.icons.map(\.path) == (0..<PageTags.most).map { "/c\($0)" } + ["/favicon.ico"])
    }

    // MARK: What isn't a tag

    @Test(arguments: [
        "<!-- * -->", "<!-- > * -->", "<!--* --!>", "<script>*</script>", "<SCRIPT async>'<b>' *</SCRIPT >",
        "<style>*</style>", "<textarea>*</textarea>", "<template>*</template>", "<noframes>*</noframes>",
        "<script>'</scripts>' *</script>", "<p data-x='*'>", "<p data-x=\"*\">", "</head>*", "<body>*", "<!--*",
        "<script>*",
        "<svg>*</svg>", "<title>A</title <meta property=og:image content=/no>",
        "<metadata <meta property=og:image content=/no>", "<!DOCTYPE <meta property=og:image content=/no>",
    ])
    func ignoresWhatIsNoTag(_ around: String) throws {
        let tag = "<meta property=og:image content=/no><link rel=icon href=/no>"
        let tags = try read(around.replacing("*", with: tag))
        #expect(tags.images.isEmpty && tags.icons.count == 1)
    }

    @Test(arguments: [
        "<!-- x -->", "<!-->", "<!--->", "<!---->", "<!-- -- x --!>", "<script>'<!--'</script>", "<script></script>",
        "<noscript>x</noscript>", "<style>a > b {}</style>", "<title><!-- x</title>", "<a b='>' c=\">\" d=a'b>",
        "<!x '>",
    ])
    func goesOnAfterwards(_ before: String) throws {
        #expect(try images(before + "<meta property=og:image content=/x>") == ["https://a.com/x"])
    }

    // MARK: Length

    @Test func aLongTitleIsCut() throws {
        #expect(try read("<title>\(String(repeating: "a", count: 400))</title>").title?.count == 300)
        let families = String(repeating: "👩‍👩‍👧‍👦", count: 400)
        let title = try #require(try read("<title>\(families)</title>").title)
        #expect(title.count == 300 && families.hasPrefix(title))
        // Where it is cut to be read, in the middle of a character, costs nothing either.
        for start in ["", "a", "ab"] {
            let title = try read("<title>\(start)\(String(repeating: "語", count: 9_000))</title>").title
            #expect(title == start + String(repeating: "語", count: 300 - start.count))
        }
        let marks = "a" + String(repeating: "\u{301}", count: 400_000)
        #expect(try #require(try read("<title>\(marks)</title>").title).utf8.count < 20_000)
    }

    @Test func onlyTheFirstMegabyteCounts() throws {
        let filling = String(repeating: " ", count: 1 << 20)
        #expect(try read(filling + "<title>A</title>").title == nil)
    }

    // MARK: Encodings

    private static let shiftJIS = String.Encoding.shiftJIS
    private static let word = "日本語の表ソ"

    private func encoded(_ text: String, _ encoding: String.Encoding) throws -> Data {
        try #require(text.data(using: encoding))
    }

    @Test(arguments: [
        ("text/html; charset=Shift_JIS", ""), ("text/html;CHARSET=\"shift_jis\"; x=y", ""),
        (nil, "<meta charset=Shift_JIS>"),
        ("text/html", "<meta charset='x-sjis'>"), ("text/html; charset=nonsense", "<meta charset=sjis>"),
        (nil, "<meta http-equiv=Content-Type content='text/html; charset=Shift_JIS'>"),
        // The header is right, whatever the page says.
        ("text/html; charset=shift_jis", "<meta charset=utf-8>"),
    ])
    func readsShiftJIS(_ type: String?, _ tag: String) throws {
        // The title comes before the tag too, and two of its characters end in the byte of a backslash.
        for html in ["<title>\(Self.word)</title>\(tag)", "\(tag)<meta property='og:title' content='\(Self.word)'>"] {
            #expect(try read(encoded(html, Self.shiftJIS), type: type).title == Self.word)
        }
    }

    @Test(arguments: [
        ("text/html; charset=ISO-8859-1", ""), (nil, "<meta charset=iso-8859-1>"), (nil, "<meta charset=latin1>"),
        (nil, ""),
    ])
    func readsLatin1(_ type: String?, _ tag: String) throws {
        // As browsers do, it is read as Windows' form of it, which has more signs.
        let html = try encoded("\(tag)<title>Füße – “é”</title>", .windowsCP1252)
        #expect(try read(html, type: type).title == "Füße – “é”")
    }

    @Test func readsWideEncodings() throws {
        let html = "<title>\(Self.word)</title>"
        let wide: [(start: Data, encoding: String.Encoding)] = [
            (Data([0xFF, 0xFE]), .utf16LittleEndian), (Data([0xFE, 0xFF]), .utf16BigEndian),
        ]
        for (start, encoding) in wide {
            let data = try encoded(html, encoding)
            #expect(try read(start + data + [0x41], type: "text/html; charset=x").title == Self.word)
            let name = encoding == .utf16BigEndian ? "utf-16be" : "utf-16le"
            #expect(try read(data, type: "text/html; charset=\(name)").title == Self.word)
        }
        #expect(try read(Data([0xEF, 0xBB, 0xBF]) + Data(html.utf8), type: "x; charset=shift_jis").title == Self.word)
        #expect(try read(encoded(html, .iso2022JP), type: "text/html; charset=iso-2022-jp").title == Self.word)
        // A page that could be read for this tag isn't UTF-16.
        #expect(try read("<meta charset=utf-16>" + html).title == Self.word)
        #expect(try read(Data(html.utf8), type: "text/html; charset=").title == Self.word)
    }

    @Test func aBrokenCharacterCostsOnlyItself() throws {
        let start = Data("<title>A".utf8)
        let end = Data("B</title>".utf8)
        #expect(try read(start + [0xFF] + end, type: "text/html; charset=utf-8").title == "A\u{FFFD}B")
        #expect(try read(start + [0xFD] + end, type: "text/html; charset=shift_jis").title == "A\u{FFFD}B")
    }

    // MARK: Hostile pages

    /// Numbers that are the same in every run.
    private struct Numbers: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 32)
        }
    }

    private static let pieces = [
        "<", ">", "</", "<!--", "-->", "--!>", "<!", "<?", "\"", "'", "=", "/", " ", "&", "&#", "&#x", ";", "&amp;",
        "a",
        "<meta ", "property=", "og:title", "og:image", "content=", "<title>", "</title>", "<script>", "</script>",
        "<link ",
        "rel=icon ", "href=", "<base ", "charset=", "utf-8", "shift_jis", "utf-16", "iso-2022-jp", "\0", "\u{1B}$B",
        "é", "//",
        "http://", "\u{202E}", "\u{301}", "\n",
    ]

    @Test(.timeLimit(.minutes(2))) func randomPagesDoNoHarm() throws {
        var numbers = Numbers(state: 7)
        let types = [
            nil, "", "charset", "a;charset=\"", "a;charset=shift_jis", "a;charset=utf-16", "a;charset=iso-2022-jp",
        ]
        for round in 0..<4_000 {
            var data = Data()
            for _ in 0..<Int.random(in: 0..<80, using: &numbers) {
                if round.isMultiple(of: 3) {
                    data.append(UInt8.random(in: 0...255, using: &numbers))
                } else {
                    data += Data((Self.pieces.randomElement(using: &numbers) ?? "").utf8)
                }
            }
            // A slice, whose first index isn't 0.
            let tags = try read((Data([1]) + data).dropFirst(), type: types.randomElement(using: &numbers) ?? nil)
            #expect((tags.title?.count ?? 0) <= 300 && tags.title?.isEmpty != true)
            #expect((tags.images + tags.icons).allSatisfy { ["http", "https"].contains($0.scheme?.lowercased()) })
        }
    }

    /// 250 KB of each. Anything that looks at the rest of the page again and again would take minutes.
    @Test(
        .timeLimit(.minutes(2)),
        arguments: pieces + [
            "<a ", "<a b=", "<a b='", "<title", "</title", "<title></title>", "<script></script", "<!-- --",
            "<meta a=b ",
            "<meta property=og:image content=x>", "<meta property=og:title content=", "<link rel='icon ' href=x>",
            "&#9",
            "<meta property=og:image content=data:x>", "<meta charset=x>", "a=b ",
        ])
    func aLotOfTheSameIsReadSoon(_ piece: String) throws {
        let many = String(repeating: piece, count: (1 << 18) / piece.utf8.count)
        for start in ["", "<meta ", "<title>", "<meta property=og:title content='", "<link href=x rel='"] {
            let start = Data((start + many).utf8)
            for type in [nil, "text/html; charset=shift_jis"] {
                let time = try ContinuousClock().measure { _ = try read(start, type: type) }
                #expect(time < .seconds(30))
            }
        }
    }

    @Test func aPageCanEndAnywhere() throws {
        let page = Data(
            """
            <!-- é --><meta charset=utf-8><title>Tïtle &amp; x</title><script>x</script>
            <meta property="og:title" content="Öther"><link rel=icon href='/x'>
            """.utf8)
        for end in 0...page.count {
            let title = try read(page.prefix(end)).title
            #expect([nil, "Tïtle & x", "Öther"].contains(title))
        }
    }
}
