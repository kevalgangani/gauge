import Foundation

/// Turns System Information's word for the kind of a Bluetooth device into English, as in "Headphones".
///
/// The report may have the word in the Mac's language. macOS translates these words in a table of
/// IOBluetoothUI's, which has them in every language, so it doesn't matter which one that is.
struct BluetoothKindWords: Sendable {
    /// With macOS's own table, read only when a word isn't an English one.
    static let ofMacOS = BluetoothKindWords { ofMacOSInEnglish }

    // not a text: the report's words, for the kinds Gauge tells apart. No language has one word for two of
    // them but "Headphones" and "Headset", which Gauge treats alike.
    private static let kinds = ["Mouse", "Keyboard", "Trackpad", "Headphones", "Headset", "Speaker"]
    private static let ofMacOSInEnglish = inEnglish(
        table(at: URL(filePath: "/System/Library/Frameworks/IOBluetoothUI.framework/Resources/Localizable.loctable")))

    private let inEnglish: @Sendable () -> [String: String]

    /// With `table`: for each language, the translations by the English word.
    init(table: [String: [String: String]]) {
        let words = Self.inEnglish(table)
        self.init { words }
    }

    private init(_ inEnglish: @escaping @Sendable () -> [String: String]) {
        self.inEnglish = inEnglish
    }

    /// `word` in English, or as it is when it is no translation of a known kind.
    func english(_ word: String) -> String {
        Self.kinds.contains(word) ? word : inEnglish()[word] ?? word
    }

    private static func inEnglish(_ table: [String: [String: String]]) -> [String: String] {
        let pairs = table.values.flatMap { words in kinds.compactMap { kind in words[kind].map { ($0, kind) } } }
        return Dictionary(pairs) { first, _ in first }
    }

    /// The languages of a compiled string table; none when it isn't there.
    private static func table(at url: URL) -> [String: [String: String]] {
        guard let data = try? Data(contentsOf: url),
            let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [:] }
        return table.compactMapValues { $0 as? [String: String] }
    }
}
