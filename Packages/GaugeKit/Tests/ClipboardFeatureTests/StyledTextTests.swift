import Foundation
import Testing

@testable import ClipboardFeature

/// Pins that a form with styles doesn't keep a word the user doesn't want saved. When in doubt it is left out:
/// the text itself is still saved.
@Suite struct StyledTextTests {
    private func styled(_ type: String, _ data: Data) -> Copied {
        let plain = ClipForm(type: "public.utf8-plain-text", data: Data("plain".utf8))
        return Copied(
            kind: .text, text: "plain", forms: [plain, ClipForm(type: type, data: data)], source: ClipSource())
    }

    /// Whether the form with styles is kept beside a plain text without the word.
    private func keeps(_ type: String, _ data: Data, _ word: String = "secret project") -> Bool {
        let forms = IgnoreRules(words: [word]).applied(to: styled(type, data))?.forms.map(\.type)
        #expect(forms?.first == "public.utf8-plain-text")
        return forms?.last == type
    }

    // MARK: HTML

    @Test(arguments: [
        "<p>My SECRET Project</p>", "<p>my se<b>cret</b> pro<i>ject</i></p>", "secret<br>\n  project",
        "<td>secret</td><td>project</td>", "secret&nbsp;project", "&#115;ecret&#x20;project", "&#115ecret project",
        "<a title='a > b'>secret</a> project", "<a title = \"a > b\">se</a>cret project", "a < b secret project",
        "<!-- a --><style>p{}</style>secret project", "secr&shy;et project", "<p don't>se<b>cret</b> project</p>",
        // Words split by any tag, also by one that is a space for the other word.
        "se<label>cret</label> project", "<nobr>sec</nobr>ret project", "sec<o:p></o:p>ret project",
        "se<b>cret</b><br>project", "se<!-- a > b -->cret project", "<title>se&#99;ret project</title>",
        "se<style>a > b</style>cret project",
        // What browsers show in spite of their form.
        "secret&nbsp project", "<!-- a --!>secret project<!-- b -->", "<title><!-- </title>secret project<!-- -->",
        "<!-- a --!>se<b>cret project<!-- b -->", "<title><!-- </title>se<b>cret project<!-- -->",
        "<!-->se<b>cret project<!-- -->", "<a =\">se<b>cret project<a =\">",
    ])
    func aWordOnlyInHTMLLeavesTheHTMLOut(_ html: String) {
        #expect(!keeps("public.html", Data(html.utf8)))
        #expect(!keeps("public.html", Data("\u{FEFF}\(html)".utf16.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })))
    }

    /// Nobody sees it there, but it would be saved.
    @Test(arguments: [
        "<p class=\"secret project\">a</p>", "<!-- Secret Project -->a", "<style>/* secret project */</style>a",
        "<a title=\"secret&nbsp;project\">a</a>",
        // Browsers know these without the semicolon.
        "<a title=\"secret&nbsp project\">a</a>", "<a title='secret&nbsp\nproject'>a</a>",
        "<a title=\"&#115ecret project\">a</a>", "<a title=\"&#115ecret; project\">a &#115ecret project</a>",
        "<a title=\"secret&#x20project\">a</a>", "<a title=\"secr&shy&shy;et project\">a</a>",
    ])
    func aWordInTheMarkupLeavesTheHTMLOut(_ html: String) { #expect(!keeps("public.html", Data(html.utf8))) }

    @Test func aWordInAnAddressLeavesTheHTMLOut() {
        let html = Data("<a href=\"https://a.com/?q=1&copy=Falcon\">a</a>".utf8)
        #expect(!keeps("public.html", html, "falcon") && !keeps("public.html", html, "copy"))
        #expect(keeps("public.html", html, "eagle"))
    }

    /// Without a semicolon it is no character when more of a name or a `=` follows.
    @Test func thePartsOfAnAddressStayAsTheyAre() {
        let html = Data("<a href=\"https://a.com/?a=1&b=2&nbsp=3&nbspace=4&#=5\">a</a>".utf8)
        for word in ["?a=1&b=2&", "2&nbsp=3", "&nbspace=4&#=5"] { #expect(!keeps("public.html", html, word)) }
        #expect(keeps("public.html", html))
    }

    @Test func aLetterWrittenByNameNeedsNoSemicolon() {
        #expect(!keeps("public.html", Data("<a title=\"caf&eacute\">a</a>".utf8), "café"))
    }

    @Test(arguments: [
        "<p>My project &amp; caf&eacute;, 1 < 2 &#8364;</p>", "<!--StartFragment--><b>secret</b><!--EndFragment-->",
        "<meta charset='utf-8'><title>a</title><style><!-- p{} --></style><p>a</p>", "",
        "<!--[if gte mso 9]><xml></xml><![endif]--><p>a<o:p></o:p></p>",
    ])
    func otherHTMLIsKept(_ html: String) { #expect(keeps("public.html", Data(html.utf8))) }

    @Test(arguments: [
        "a<!-- b", "a<p title=\"b", "<style>a", "&madeup;", "AT&T", "a\u{1B}$B", "<title>a<b>c</title>", "<title>a",
        "<svg><style><b></style></svg>", "<xmp><!-- </xmp>", "<plaintext>", "</ a>", "&#150;", "&#x110000;",
    ])
    func oddHTMLIsLeftOut(_ html: String) {
        #expect(!keeps("public.html", Data(html.utf8)))
        #expect(IgnoreRules(words: [" "]).applied(to: styled("public.html", Data(html.utf8)))?.forms.count == 2)
    }

    @Test func whatIsInAnotherEncodingOrTooLongIsLeftOut() {
        #expect(!keeps("public.html", Data([0x3C, 0x70, 0x3E, 0xE9, 0xFF])))
        #expect(!keeps("public.html", Data(repeating: 0x61, count: StyledText.sizeLimit + 1)))
        #expect(keeps("public.html", Data(repeating: 0x61, count: StyledText.sizeLimit)))
    }

    /// The longest that is read, made to take long.
    @Test(arguments: ["<", "<!", "<a ", "&", "<b>", "&#", "<a b='", "<!-- -->", "</style", "&amp;", "<title>", "&a"])
    func nastyHTMLTakesNoTime(_ part: String) {
        let html = Data(String(repeating: part, count: StyledText.sizeLimit / part.utf8.count).utf8)
        let time = ContinuousClock().measure { _ = keeps("public.html", html) }
        #expect(time < .seconds(3))
    }

    // MARK: RTF

    @Test(arguments: [
        #"{\rtf1 my \b secret\b0\~pro\i ject}"#, #"{\rtf1{\fonttbl{\f0 Arial;}}\f0 secret\par project}"#,
        #"{\rtf1{\info{\title secret project}}a}"#, #"{\rtf1 x\fonttbl{\f0 a;}se\b cret project}"#,
        #"{\rtf1 \{\fonttbl{\f0 a;}se\b cret project}"#, #"{\rtf1 \u115 ?ecret project}"#,
        // What is in a group that is passed over, or after bytes that only some readers pass over.
        #"{\rtf1{\fonttbl\f0 \bin2 }}se\b cret project}"#, #"{\rtf1{\fonttbl{\f0 Helvetica;}se\b cret project}}"#,
        #"{\rtf1 a{\pict\bin1 }}b}"#,
        // Text among the fonts, beside other text.
        #"{\rtf1 x{\fonttbl{\f0 Helvetica;}se\b cret project}}"#, #"{\rtf1{\fonttbl{\f0 a;}se\b cret project;}x}"#,
        #"{\rtf1{\fonttbl\f0 a;se\b cret project;}x}"#, #"{\rtf1{\fonttbl{\f0 a;se\b cret project}}x}"#,
        #"{\rtf1{\fonttbl{\f0 se\b cret project;}}x}"#, #"{\rtf1{\fonttbl{\f0 a;}{se\b cret project}}x}"#,
        #"{\rtf1{\fonttbl se\b cret project{\f0 a;}}x}"#, #"{\rtf1{\fonttbl{\f0{\b se}cret project;}}x}"#,
    ])
    func aWordOnlyInRTFLeavesTheRTFOut(_ rtf: String) { #expect(!keeps("public.rtf", Data(rtf.utf8))) }

    @Test(arguments: [
        #"{\rtf1\ansi\ansicpg1252{\fonttbl\f0\fswiss\fcharset0 Helvetica;}\f0 my project, caf\'e9}"#,
        #"{\rtf1\ansi\ansicpg1252{\fonttbl{\f0\fcharset204 Arial;}}\f0 my project}"#,
        // As Word and macOS write their fonts.
        #"{\rtf1\ansi\ansicpg1252{\fonttbl{\f0\fbidi \froman\fcharset0\fprq2{\*\panose 0202}Times{\*\falt T\'e9};}"#
            + "\r\n{\\f1\\fnil Two;}{\\f37\\fbidi \\fswiss Three;}}\\f0 my project}",
        #"{\rtf1{\fonttbl\f0\fswiss\fcharset0 Helvetica-Bold;\f1\fnil .SFNS;}{\colortbl;\red255;}\f0 my project}"#,
        // Only looks like the other one: the tray of a printer.
        #"{\rtf1\ansi\binfsxn7{\fonttbl{\f0 Arial;}}\f0 my project}"#,
        "{\\rtf1\\adeflang1025\\ansi\r\n\\ansicpg1252{\\fonttbl{\\f0 Arial;}}\\f0 caf\\'e9}",
    ])
    func otherRTFIsKept(_ rtf: String) { #expect(keeps("public.rtf", Data(rtf.utf8))) }

    /// What a byte above 127 means depends on the font, and no font is looked up.
    @Test func lettersOfAnotherAlphabetAreReadOrLeaveTheRTFOut() {
        let accent = #"{\rtf1\ansi\ansicpg1252{\fonttbl\f0\fcharset0 Helvetica;}\f0 caf\b \'e9}"#
        #expect(!keeps("public.rtf", Data(accent.utf8), "café"))
        // Said after the letter, the code page comes too late.
        for late in [
            #"{\rtf1{\fonttbl{\f0 Helvetica;}}\plain caf\b \'e9\ansicpg1252 }"#,
            #"{\rtf1 caf\b \'e9\ansicpg1252 }"#, #"{\rtf1{\fonttbl{\f0 a;}}\ansicpg1252 caf\b \'e9}"#,
        ] { #expect(!keeps("public.rtf", Data(late.utf8), "café")) }
        let cyrillic = #"{\rtf1\ansi\ansicpg1252{\fonttbl{\f0\fcharset204 Arial;}}\f0\'e0\'e1}"#
        #expect(!keeps("public.rtf", Data(cyrillic.utf8)))
        #expect(!keeps("public.rtf", Data(#"{\rtf1 \'e9}"#.utf8)))
        #expect(!keeps("public.rtf", Data("no RTF".utf8)))
    }

    /// macOS looks for each font that isn't there, which takes milliseconds.
    @Test func manyMissingFontsTakeNoTime() {
        func fonts(_ name: String, number: (Int) -> Int = { $0 }) -> String {
            (0..<10_000).map { #"{\f\#(number($0))\fnil \#(name)\#($0)\#(UInt32.random(in: 0 ... .max));}"# }.joined()
        }
        let use = (0..<10_000).map { #"\f\#($0) a"# }.joined()
        let eachUsed = (0..<2000).map { #"{\fonttbl{\f0 Gone\#($0)\#(UInt32.random(in: 0 ... .max));}}\f0 a"# }
        for rtf in [
            #"{\rtf1{\fonttbl"# + fonts("Lost") + "}" + use + "}",
            #"{\rtf1{\fonttbl"# + fonts("Same") { $0 % 2 } + "}" + use + "}",
            #"{\rtf1{\*\fonttbl"# + fonts("Star") + "}" + use + "}",
            #"{\rtf1{\fonttbl1"# + fonts("One") + "}" + use + "}",
            #"{\rtf1"# + fonts("Outside") + use + "}", #"{\rtf1"# + eachUsed.joined() + "}",
        ] {
            let time = ContinuousClock().measure { _ = keeps("public.rtf", Data(rtf.utf8)) }
            #expect(time < .seconds(1))
        }
    }
}
