import CoreGraphics
import Testing

@testable import CopyTextFeature

/// Pins how a line with Hindi and English words is put together from a reading of each language.
@Suite struct MixedLinesTests {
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
        #expect(MixedLines.merged(hindi, .hindi, english: english) == whole)
    }

    @Test func aLineWithHindiTakesThePlaceOfTheSameOne() {
        let found = MixedLines.corrected(
            [line("Title", y: 0.8), line("ki alușt !"), line("End", y: 0.2)],
            readings: [.init(script: .hindi, line: line("Ki खोपड़ी !", y: 0.505))],
            english: [line("Title", y: 0.8), line("ki aușt !", y: 0.495)])
        #expect(found.map(\.text) == ["Title", "ki खोपड़ी !", "End"])
    }

    /// The first reading may see one line as two.
    @Test func thePartsOfALineAreReplacedTogether() {
        let found = MixedLines.corrected(
            [line("Best", width: 0.3), line("of 2024", x: 0.6, width: 0.3)],
            readings: [.init(script: .hindi, line: line("Best गाने of 2024"))],
            english: [line("Best TT of 2024")])
        #expect(found.map(\.text) == ["Best गाने of 2024"])
    }

    @Test func aColumnBesideItStays() {
        let found = MixedLines.corrected(
            [line("aușt", width: 0.4), line("Price", x: 0.5, width: 0.4)],
            readings: [.init(script: .hindi, line: line("खोपड़ी", width: 0.4))],
            english: [])
        #expect(found.map(\.text) == ["खोपड़ी", "Price"])
    }

    /// A reading that knows only Hindi sees some in other scripts too.
    @Test(arguments: ["请选择屏幕", "設定を開いて", "한국어 문장", "مرحبا بك", "Привет мир"])
    func otherScriptsStay(text: String) {
        #expect(
            MixedLines.corrected([line(text)], readings: [.init(script: .hindi, line: line("णमम लम"))], english: [])
                .map(\.text) == [text])
    }

    /// A Hindi word is taken for Russian letters too, in a line that is English otherwise.
    @Test func aFewLettersOfAnotherScriptAreReplaced() {
        let found = MixedLines.corrected(
            [line("31Фт Weather: 32°C")], readings: [.init(script: .hindi, line: line("आज का Weather: 32°C"))],
            english: [line("31t Weather: 32°C")])
        #expect(found.map(\.text) == ["आज का Weather: 32°C"])
    }

    @Test func aRupeeSignIsFoundInEnglishToo() {
        let found = MixedLines.corrected(
            [line("·499 only")], readings: [.init(script: .hindi, line: line("₹499 only"))],
            english: [line("·499 only")])
        #expect(found.map(\.text) == ["₹499 only"])
    }

    /// Rather a Hindi word misread than the whole line in pieces.
    @Test func aLineInPiecesReplacesNothing() {
        let good = "Order a 3i, Free Delivery"
        let found = MixedLines.corrected(
            [line(good)], readings: [.init(script: .hindi, line: line("O dr करें Fr e D l v y"))], english: [line(good)])
        #expect(found.map(\.text) == [good])
    }

    @Test func aPartOfALineDoesNotReplaceAllOfIt() {
        let found = MixedLines.corrected(
            [line("A long line of text")], readings: [.init(script: .hindi, line: line("मम", width: 0.75))], english: []
        )
        #expect(found.map(\.text) == ["A long line of text"])
    }

    @Test func whatIsHindi() {
        #expect(MixedScript.hindi.isIn("ki खोपड़ी"))
        #expect(!MixedScript.hindi.isIn("FULL MOVIE ।"))
        #expect(!MixedScript.hindi.isIn("म 15"))
        #expect(MixedScript.hindi.isIn("₹499"))
    }

    /// As macOS read them, with and without being told the language.
    @Test(arguments: [
        (MixedScript.chineseAndJapanese, "Tokyo 限定 Free Delivery", "Tokyo BEE Free Delivery"),
        (.chineseAndJapanese, "Beijing 今天 Free Delivery", "Beijing A Free Delivery"),
        (.korean, "Seoul 오늘 Free Delivery", "Seoul 9 Free Delivery"),
        (.thai, "Bangkok วันนี้ Free Delivery", "Bangkok w Free Delivery"),
        (.arabic, "Dubai الآن Free Delivery", "Dubai ¿I Free Delivery"),
    ])
    func otherScriptsAreFoundToo(script: MixedScript, reading: String, english: String) {
        let found = MixedLines.corrected(
            [line(english)], readings: [.init(script: script, line: line(reading))], english: [line(english)])
        #expect(found.map(\.text) == [reading])
    }

    /// What macOS read of one line in three languages.
    @Test func aLineGoesToTheSurestReading() {
        let film = line("ki alușt ! | FULL MOVIE |")
        let hindi = MixedLines.Reading(script: .hindi, line: line("Ki खोपड़ी ! | FULL MOVIE ।"), confidence: 1)
        let thai = MixedLines.Reading(script: .thai, line: line("ki สนธุธุ ! | FULL MOVIE |"), confidence: 0.5)
        for readings in [[hindi, thai], [thai, hindi]] {
            let found = MixedLines.corrected([film], readings: readings, english: [film])
            #expect(found.map(\.text) == ["ki खोपड़ी ! | FULL MOVIE |"])
        }
    }

    @Test func ofTwoThatAreAsSureTheFirstCounts() {
        let text = line("Best BE of 2024")
        let found = MixedLines.corrected(
            [text],
            readings: [
                .init(script: .chineseAndJapanese, line: line("Best 音楽 of 2024")),
                .init(script: .korean, line: line("Best 팝부팝 of 2024")),
            ], english: [text])
        #expect(found.map(\.text) == ["Best 音楽 of 2024"])
    }

    /// Japanese and Chinese write some characters in their own way: macOS chose the right one already.
    @Test func aLineThatWasRecognizedStays() {
        let found = MixedLines.corrected(
            [line("请选择屏幕上的区域")], readings: [.init(script: .chineseAndJapanese, line: line("請選択屏幕上的区域"))], english: [])
        #expect(found.map(\.text) == ["请选择屏幕上的区域"])
    }

    @Test func theLanguagesOfTheMacAreLookedFor() {
        #expect(MixedScript.standard(preferredLanguages: ["en-IN"]) == [.hindi])
        #expect(
            MixedScript.standard(preferredLanguages: ["en-US", "zh-Hant-TW", "ko"]) == [
                .hindi, .chineseAndJapanese, .korean,
            ])
        #expect(MixedScript.standard(preferredLanguages: ["ja-JP"]) == [.hindi, .chineseAndJapanese])
    }

    @Test func eachScriptHasANameOfItsOwn() {
        #expect(Set(MixedScript.allCases.map(\.name)).count == MixedScript.allCases.count)
        #expect(MixedScript.allCases.allSatisfy { !$0.name.isEmpty })
    }
}
