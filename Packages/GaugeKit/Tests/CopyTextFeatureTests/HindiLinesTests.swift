import CoreGraphics
import Testing

@testable import CopyTextFeature

/// Pins how a line with Hindi and English words is put together from a reading of each language.
@Suite struct HindiLinesTests {
    private func line(_ text: String, x: CGFloat = 0, y: CGFloat = 0.5, width: CGFloat = 0.9) -> ReadText.Line {
        .init(text: text, frame: CGRect(x: x, y: y, width: width, height: 0.1))
    }

    /// What macOS read in the title of a film, in Hindi and in English.
    @Test(arguments: [
        ("Ki खोपड़ी ! | FULL MOVIE ।", "ki aușt ! | FULL MOVIE |", "ki खोपड़ी ! | FULL MOVIE |"),
        ("Jethalal ne क्यों फोड़ी Bhide", "Jethalal ne u) ușt Bhide", "Jethalal ne क्यों फोड़ी Bhide"),
        // The English reading makes one word of two, or none.
        ("Jethalal ne क्यों फोड़ी Bhide", "Jethalal ne șt Bhide", "Jethalal ne क्यों फोड़ी Bhide"),
        ("Best गाने 0f 2024", "Best of 2024", "Best गाने 0f 2024"),
        ("Order करें Frea Delivery", "Order at Free Delivery", "Order करें Free Delivery"),
        ("मेरा नाम", "HRT", "मेरा नाम"), ("मेरा नाम", "", "मेरा नाम"),
        // Only the Hindi reading knows the sign.
        ("PriCe: ₹1,499 सिर्फ आज", "Price: ·1,499 fat 313l", "Price: ₹1,499 सिर्फ आज"),
        ("Total ₹ 12,050", "Total · 12,050", "Total ₹ 12,050"),
        // The Hindi reading pulls the letters of a long line apart.
        ("T a a rak Mehta का चश्मा - Episode 4021", "Taarak Mehta 3м - Episode 4021", "Taarak Mehta का चश्मा - Episode 4021"),
        ("O r d er करें अभी, Free D e livery", "Order a 3i, Free Delivery", "Order करें अभी, Free Delivery"),
        (
            "O r d er करें अभी, Fre Delivery o  - o r der s", "Order a 3i, Free Delivery on all orders",
            "Order करें अभी, Free Delivery on all orders"
        ),
        // A full stop of Hindi stays one.
        ("यह ठीक है ।", "us ota g |", "यह ठीक है ।"), ("यह ठीक है।", "us ota gl", "यह ठीक है।"),
    ])
    func eachLanguageGivesItsWords(hindi: String, english: String, whole: String) {
        #expect(HindiLines.merged(hindi: hindi, english: english) == whole)
    }

    @Test func aLineWithHindiTakesThePlaceOfTheSameOne() {
        let found = HindiLines.corrected(
            [line("Title", y: 0.8), line("ki alușt !"), line("End", y: 0.2)],
            hindi: [line("Ki खोपड़ी !", y: 0.505)], english: [line("Title", y: 0.8), line("ki aușt !", y: 0.495)])
        #expect(found.map(\.text) == ["Title", "ki खोपड़ी !", "End"])
    }

    /// The first reading may see one line as two.
    @Test func thePartsOfALineAreReplacedTogether() {
        let found = HindiLines.corrected(
            [line("Best", width: 0.3), line("of 2024", x: 0.6, width: 0.3)], hindi: [line("Best गाने of 2024")],
            english: [line("Best TT of 2024")])
        #expect(found.map(\.text) == ["Best गाने of 2024"])
    }

    @Test func aColumnBesideItStays() {
        let found = HindiLines.corrected(
            [line("aușt", width: 0.4), line("Price", x: 0.5, width: 0.4)], hindi: [line("खोपड़ी", width: 0.4)],
            english: [])
        #expect(found.map(\.text) == ["खोपड़ी", "Price"])
    }

    /// A reading that knows only Hindi sees some in other scripts too.
    @Test(arguments: ["请选择屏幕", "設定を開いて", "한국어 문장", "مرحبا بك", "Привет мир"])
    func otherScriptsStay(text: String) {
        #expect(HindiLines.corrected([line(text)], hindi: [line("णमम लम")], english: []).map(\.text) == [text])
    }

    /// A Hindi word is taken for Russian letters too, in a line that is English otherwise.
    @Test func aFewLettersOfAnotherScriptAreReplaced() {
        let found = HindiLines.corrected(
            [line("31Фт Weather: 32°C")], hindi: [line("आज का Weather: 32°C")], english: [line("31t Weather: 32°C")])
        #expect(found.map(\.text) == ["आज का Weather: 32°C"])
    }

    @Test func aRupeeSignIsFoundInEnglishToo() {
        let found = HindiLines.corrected(
            [line("·499 only")], hindi: [line("₹499 only")], english: [line("·499 only")])
        #expect(found.map(\.text) == ["₹499 only"])
    }

    /// Rather a Hindi word misread than the whole line in pieces.
    @Test func aLineInPiecesReplacesNothing() {
        let good = "Order a 3i, Free Delivery"
        let found = HindiLines.corrected(
            [line(good)], hindi: [line("O dr करें Fr e D l v y")], english: [line(good)])
        #expect(found.map(\.text) == [good])
    }

    @Test func aPartOfALineDoesNotReplaceAllOfIt() {
        let found = HindiLines.corrected([line("A long line of text")], hindi: [line("मम", width: 0.75)], english: [])
        #expect(found.map(\.text) == ["A long line of text"])
    }

    @Test func whatIsHindi() {
        #expect(HindiLines.hasHindi("ki खोपड़ी"))
        #expect(!HindiLines.hasHindi("FULL MOVIE ।"))
        #expect(!HindiLines.hasHindi("म 15"))
        #expect(HindiLines.hasHindi("₹499"))
    }
}
