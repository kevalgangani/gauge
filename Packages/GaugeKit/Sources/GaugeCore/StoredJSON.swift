import Foundation

/// Reads JSON lists and dictionaries saved in `UserDefaults` without losing them to one bad
/// entry or to a change in a later version.
///
/// Each entry is decoded on its own, so an entry that no longer reads is dropped and the rest
/// are kept. When anything is dropped, or the whole value is unreadable, the saved data is
/// first copied to `<key>.unreadable`, so the next save can't destroy the only copy.
public enum StoredJSON {
    /// The suffix of the key that keeps a copy of data that didn't fully read.
    public static let quarantineSuffix = ".unreadable"

    private static let logger = Log.logger(category: "settings")

    /// The dictionary saved under `key`, keeping every entry that still reads. Empty when
    /// nothing is saved.
    public static func dictionary<Value: Decodable>(
        _ type: Value.Type, forKey key: String, in defaults: UserDefaults
    ) -> [String: Value] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return dictionary(type, from: data, key: key, defaults: defaults)
    }

    /// `data`, read as a dictionary saved under `key`, keeping every entry that still reads.
    public static func dictionary<Value: Decodable>(
        _ type: Value.Type, from data: Data, key: String, defaults: UserDefaults
    ) -> [String: Value] {
        guard let lossy = try? JSONDecoder().decode([String: Lossy<Value>].self, from: data) else {
            quarantine(data, key: key, defaults: defaults, reason: "unreadable")
            return [:]
        }
        let values = lossy.compactMapValues(\.value)
        if values.count < lossy.count {
            // not a text: written to the log.
            quarantine(data, key: key, defaults: defaults, reason: "\(lossy.count - values.count) entries unreadable")
        }
        return values
    }

    /// The list saved under `key`, keeping every entry that still reads, in order. Empty when
    /// nothing is saved.
    public static func array<Element: Decodable>(
        _ type: Element.Type, forKey key: String, in defaults: UserDefaults
    ) -> [Element] {
        guard let data = defaults.data(forKey: key) else { return [] }
        guard let lossy = try? JSONDecoder().decode([Lossy<Element>].self, from: data) else {
            quarantine(data, key: key, defaults: defaults, reason: "unreadable")
            return []
        }
        let values = lossy.compactMap(\.value)
        if values.count < lossy.count {
            // not a text: written to the log.
            quarantine(data, key: key, defaults: defaults, reason: "\(lossy.count - values.count) entries unreadable")
        }
        return values
    }

    private static func quarantine(_ data: Data, key: String, defaults: UserDefaults, reason: String) {
        defaults.set(data, forKey: key + quarantineSuffix)
        logger.error("Saved setting \(key, privacy: .public) was \(reason, privacy: .public); kept a copy")
    }
}

/// One entry that decodes to nil instead of failing the whole list.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Value.self)
    }
}
