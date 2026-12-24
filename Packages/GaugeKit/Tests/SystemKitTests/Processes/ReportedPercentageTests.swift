import Testing

@testable import SystemKit

@Suite struct ReportedPercentageTests {
    @Test(arguments: [
        ("89%", 0.89), ("0%", 0), ("100%", 1), ("7\u{a0}%", 0.07), ("%61", 0.61), (" 7 % ", 0.07),
        ("٨٩٪\u{61c}", 0.89), ("\u{200e}89%\u{200e}", 0.89), ("８９％", 0.89),
    ])
    func aPercentageIsReadInAnyLanguage(text: String, fraction: Double) {
        #expect(ReportedPercentage.fraction(text) == fraction)
    }

    @Test(arguments: ["", "%", "50", "101%", "0089%", "8.5%", "8,5 %", "-5%", "1 2%", "Unknown", "89% left"])
    func anythingElseIsNone(text: String) {
        #expect(ReportedPercentage.fraction(text) == nil)
    }
}
