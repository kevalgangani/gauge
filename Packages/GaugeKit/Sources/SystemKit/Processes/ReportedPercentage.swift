import Foundation

/// A percentage in a report of System Information, which writes it as the Mac's language does: "89%",
/// "89 %", "%89" in Turkish, "٨٩٪" in Arabic.
enum ReportedPercentage {
    /// `text` as a 0...1 fraction; `nil` when it is no whole percentage from 0 to 100.
    static func fraction(_ text: String) -> Double? {
        // not a text: the percent signs of all languages.
        let signs = CharacterSet(charactersIn: "%٪％﹪")
        // Arabic and Hebrew have marks for the direction of writing around the sign.
        let around = signs.union(.whitespaces).union(.controlCharacters)
        let number = text.trimmingCharacters(in: around)
        let digits = number.compactMap(\.wholeNumberValue)
        guard text.rangeOfCharacter(from: signs) != nil, (1...3).contains(number.count),
            digits.count == number.count
        else { return nil }
        let percent = digits.reduce(0) { $0 * 10 + $1 }
        return percent <= 100 ? Double(percent) / 100 : nil
    }
}
