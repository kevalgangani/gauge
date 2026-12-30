import Foundation

/// A script whose words macOS's text recognition mistakes for Latin letters in a line that is mostly English.
/// It reads them when it is told of the language, and of several languages it heeds only the first. So each script
/// takes a reading of its own.
enum MixedScript: String, CaseIterable, Sendable {
    case hindi
    /// They share their characters, and a reading.
    case chineseAndJapanese
    case korean
    case thai
    case arabic

    /// The languages it is for, as BCP 47 codes. The first is the one named to macOS.
    var languages: [String] {
        switch self {
        case .hindi: ["hi-IN", "mr-IN"]
        case .chineseAndJapanese: ["ja-JP", "zh-Hans"]
        case .korean: ["ko-KR"]
        case .thai: ["th-TH"]
        case .arabic: ["ar-SA"]
        }
    }

    /// How sure macOS has to be of a reading. What it takes for Hindi in another script it is hardly sure of, but
    /// neither is it of most Arabic it reads right.
    var minimumConfidence: Float { self == .arabic ? 0.3 : 0.5 }

    /// The names of the languages in the user's language, such as "Chinese and Japanese".
    var name: String {
        let names = languages.compactMap { language in
            Locale(identifier: language).language.languageCode
                .flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) }
        }
        let list = ListFormatter.localizedString(byJoining: names)
        return list.prefix(1).localizedUppercase + list.dropFirst()
    }

    /// Those to look for until the user chooses: Hindi, and what is among the languages of the Mac.
    static func standard(preferredLanguages: [String] = Locale.preferredLanguages) -> [MixedScript] {
        let codes = Set(preferredLanguages.map(code))
        return allCases.filter { $0 == .hindi || $0.languages.contains { codes.contains(code($0)) } }
    }

    private static func code(_ language: String) -> String {
        Locale(identifier: language).language.languageCode?.identifier ?? language
    }

    /// Whether `scalar` is a letter or a sign of the script. The full stops of Hindi look like other scripts' lines.
    func has(_ scalar: Unicode.Scalar) -> Bool {
        switch self {
        case .hindi: (0x900...0x97F).contains(scalar.value) && scalar != "।" && scalar != "॥"
        case .chineseAndJapanese:
            switch scalar.value {
            case 0x3041...0x30FA, 0x30FC, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: true
            default: false
            }
        case .korean: (0xAC00...0xD7A3).contains(scalar.value) || (0x1100...0x11FF).contains(scalar.value)
        case .thai: (0xE00...0xE7F).contains(scalar.value) && scalar != "฿"
        case .arabic: (0x620...0x6FF).contains(scalar.value) || (0x750...0x77F).contains(scalar.value)
        }
    }

    /// Whether only a reading in this script can be right about `word`. The rupee sign is known to the Hindi one
    /// alone.
    func owns(_ word: some StringProtocol) -> Bool {
        self == .hindi && word.contains("₹") || word.unicodeScalars.contains(where: has)
    }

    /// Whether `text` has a word in the script, and not a stray letter only; or a rupee sign, for Hindi.
    func isIn(_ text: String) -> Bool {
        self == .hindi && text.contains("₹") || text.unicodeScalars.lazy.filter(has).prefix(2).count == 2
    }
}
