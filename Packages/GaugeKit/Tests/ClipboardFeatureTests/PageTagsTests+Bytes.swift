import Foundation
import Testing

@testable import ClipboardFeature

/// Pages in all encodings, and pages made to do harm.
extension PageTagsTests {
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

    @Test(arguments: [
        ("koi8-r", "Привет"), ("windows-1251", "Привет"), ("gbk", "你好"), ("gb2312", "你好"), ("gb18030", "你好"),
        ("big5", "你好"), ("euc-jp", "日本"), ("euc-kr", "안녕"), ("iso-8859-2", "Łódź"), ("iso-8859-15", "é€"),
        ("windows-874", "ไทย"), ("macintosh", "é"),
    ])
    func readsOtherEncodings(_ name: String, _ word: String) throws {
        let code = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
        #expect(try read(encoded("<meta charset=\(name)><title>\(word)</title>", encoding)).title == word)
    }

    /// Browsers know none of these, and a page could hide from the checks of others with them.
    @Test(arguments: ["utf-7", "unicode-1-1-utf-7", "utf-32", "utf-32le", "utf-32be", "ibm037"])
    func someEncodingsAreUnknown(_ name: String) throws {
        let html = Data("<title>A+AGE-é</title>".utf8)
        #expect(try read(html, type: "text/html; charset=\(name)").title == "A+AGE-é")
        #expect(try read(Data("<meta charset=\(name)>".utf8) + html).title == "A+AGE-é")
        #expect(
            try read(
                Data("<meta charset=\(name)><meta charset=shift_jis><title>".utf8) + encoded("語</title>", Self.shiftJIS)
            ).title == "語")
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
        for round in 0..<2_000 {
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

    /// Anything that looks at the rest of the page again and again takes sixteen times as long for four times the size.
    @Test(
        .serialized, .timeLimit(.minutes(5)),
        arguments: pieces + [
            "<a ", "<a b=", "<a b='", "<title", "</title", "<title></title>", "<script></script", "<!-- --",
            "<meta a=b ",
            "<meta property=og:image content=x>", "<meta property=og:title content=", "<link rel='icon ' href=x>",
            "&#9",
            "<meta property=og:image content=data:x>", "<meta charset=x>", "a=b ",
        ])
    func aLotOfTheSameIsReadSoon(_ piece: String) async throws {
        for start in ["", "<meta ", "<title>", "<meta property=og:title content='", "<link href=x rel='"] {
            try await expectLinearTime(small: 1 << 13, large: 1 << 15) { size in
                let many = String(repeating: piece, count: size / piece.utf8.count)
                // The encoding that takes the longest to read.
                _ = try read(Data((start + many).utf8), type: "text/html; charset=shift_jis")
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
