import AppKit
import Testing

@testable import ClipboardFeature

/// Pins which styled forms of a link are taken to track. When in doubt, they are.
@Suite struct TrackingFinderTests {
    private func mayTrack(_ text: String, _ encoding: String.Encoding = .utf8) throws -> Bool {
        TrackingFinder.mayTrack(try #require(text.data(using: encoding)))
    }

    @Test(arguments: [
        "?utm_source=x", "&utm_anything=x", "&amp;fbclid=1", "?GCLID=1", "?gclid", "&yclid&b=1",
        // Percent signs, also twice.
        "?utm%5Fsource=x", "?u=https%3A%2F%2Fb.com%2F%3Futm_source%3Dx", "%253Ffbclid%253D1",
        // Escapes of HTML.
        "&#38;fbclid=1", "&#x26;utm&#95;source&#x3D;x", "&amp;amp;gclid=1", "&quest;mc&lowbar;cid&equals;1",
        // Escapes of RTF, and a line that goes on.
        "\\'3futm\\'5fsource=x", "?utm\\u95?source=x", "?utm\\u95 \\'5fsource=x", "?fbc\r\nlid=1", "?fbc\n\tlid=1",
        "\nfbclid=1",
    ])
    func found(_ text: String) throws {
        #expect(try mayTrack(text))
        #expect(try mayTrack("<a href=\"https://a.com/\(text)\">A</a>"))
    }

    @Test(arguments: [
        "", "https://a.com/?id=1&amp;b=2", "?utm=1", "?my_utm_source=1&xfbclid=2&fbclid2=3", "what fbclid is",
        "100% \\'zz \\u &#; &#x; %", "{\\rtf1\\ansi\\uc0\\u8364 a}",
    ])
    func notFound(_ text: String) throws {
        #expect(try !mayTrack(text))
    }

    @Test func wideTextIsReadToo() throws {
        #expect(try mayTrack("?utm_source=x", .utf16LittleEndian))
        #expect(try mayTrack("?utm_source=x", .utf16))
        #expect(try !mayTrack("?id=1", .utf16))
    }

    /// Reading it would hold up the pasting.
    @Test func aLongFormIsNotRead() {
        #expect(TrackingFinder.mayTrack(Data(repeating: 0x61, count: StyledText.sizeLimit + 1)))
        #expect(!TrackingFinder.mayTrack(Data(repeating: 0x61, count: StyledText.sizeLimit)))
    }
}
