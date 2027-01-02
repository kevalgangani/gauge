import Testing

@testable import ClipboardFeature

/// Pins what a link loses, and that nothing else of it changes.
@Suite struct LinkCleanerTests {
    @Test(arguments: [
        ("https://a.com/?utm_source=x&id=1&fbclid=2#top", "https://a.com/?id=1#top"),
        ("https://a.com/?utm_medium=x", "https://a.com/"),
        ("https://a.com/?q=a%20b&q=c", "https://a.com/?q=a%20b&q=c"), ("https://a.com/?UTM_Source=x", "https://a.com/"),
        // Without a value, without a path, and with an empty end.
        ("https://a.com/?gclid&b", "https://a.com/?b"), ("https://a.com?utm_source=x", "https://a.com"),
        ("https://a.com/?utm_source=x&#top", "https://a.com/#top"),
        // What stays is written as it was, also where it isn't as it should be.
        ("https://a.com/ä?q=ü+%c3%A4&&gclid=1&x=[1]", "https://a.com/ä?q=ü+%c3%A4&&x=[1]"),
        ("https://a.com/?u=https://b.com/?c=1&fbclid=2", "https://a.com/?u=https://b.com/?c=1"),
    ])
    func cleans(_ before: String, _ after: String) {
        #expect(Array(LinkCleaner.cleaned(before).utf8) == Array(after.utf8))
    }

    @Test(arguments: [
        "utm_source", "utm_anything", "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "twclid",
        "ttclid", "yclid",
    ])
    func eachOfTheseIsDropped(_ name: String) {
        #expect(LinkCleaner.cleaned("https://a.com/?a=1&\(name)=x&b=2") == "https://a.com/?a=1&b=2")
    }

    @Test(arguments: [
        "https://a.com", "https://a.com/?", "https://a.com/?&", "https://a.com/?a=1&&b#", "https://a.com/?utm=1",
        "https://a.com/?my_utm_source=1&xfbclid=2&fbclid2=3", "https://a.com/?q=utm_source",
        "https://a.com/utm_source=x", "https://a.com/#?utm_source=x", "https://a.com/?q=e\u{301}&q=\u{e9}", "",
    ])
    func allElseStaysByteForByte(_ address: String) {
        #expect(Array(LinkCleaner.cleaned(address).utf8) == Array(address.utf8))
    }
}
