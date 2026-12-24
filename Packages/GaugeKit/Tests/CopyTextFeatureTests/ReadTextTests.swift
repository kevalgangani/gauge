import CoreGraphics
import Testing

@testable import CopyTextFeature

/// Pins what goes to the clipboard.
@Suite struct ReadTextTests {
    /// Lines a tenth of the picture high, each `gap` below the one before.
    private func lines(_ texts: [String], gaps: [CGFloat] = []) -> [ReadText.Line] {
        var top: CGFloat = 1
        return texts.enumerated().map { index, text in
            if index > 0 { top -= 0.1 + (gaps.isEmpty ? 0.02 : gaps[index - 1]) }
            return ReadText.Line(text: text, frame: CGRect(x: 0, y: top - 0.1, width: 1, height: 0.1))
        }
    }

    @Test func linesStayAsTheyAre() {
        let found = ReadText(lines: lines(["One", "two"]), codes: ["code"])
        #expect(found.clipboardText(joinsLines: false) == "One\ntwo")
    }

    @Test func joinedLinesKeepTheirParagraphs() {
        let found = ReadText(lines: lines(["One", "two", "Three"], gaps: [0.02, 0.15]))
        #expect(found.clipboardText(joinsLines: true) == "One two\nThree")
    }

    @Test func chineseAndJapaneseAreJoinedWithoutASpaceAndKoreanWithOne() {
        #expect(ReadText(lines: lines(["日本語の", "テキスト"])).clipboardText(joinsLines: true) == "日本語のテキスト")
        #expect(ReadText(lines: lines(["한국어", "문장"])).clipboardText(joinsLines: true) == "한국어 문장")
        #expect(ReadText(lines: lines(["中文", "Mac"])).clipboardText(joinsLines: true) == "中文 Mac")
    }

    /// A second column begins above where the first one ended.
    @Test func aNewColumnIsNotJoined() {
        let found = ReadText(lines: [
            .init(text: "end", frame: CGRect(x: 0, y: 0, width: 0.4, height: 0.1)),
            .init(text: "Start", frame: CGRect(x: 0.5, y: 0.9, width: 0.4, height: 0.1)),
        ])
        #expect(found.clipboardText(joinsLines: true) == "end\nStart")
    }

    @Test func aCodeCountsOnlyWithoutText() {
        #expect(ReadText(codes: ["https://example.com"]).clipboardText(joinsLines: false) == "https://example.com")
        #expect(ReadText(lines: lines([" "])).clipboardText(joinsLines: false) == nil)
        #expect(ReadText().clipboardText(joinsLines: true) == nil)
    }
}
