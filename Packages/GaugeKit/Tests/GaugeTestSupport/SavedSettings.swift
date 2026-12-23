import Foundation

/// Settings as an earlier version of Gauge could have saved them.
public enum SavedSettings {
    private struct NoFixture: Error {}

    /// Every setting 1.7.0 had, each with a value that isn't its default.
    public static func from170() throws -> [String: Any] {
        guard
            let url = Bundle.module.url(
                forResource: "settings-1.7.0", withExtension: "json", subdirectory: "Fixtures"),
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        else { throw NoFixture() }
        return saved.mapValues(decoded)
    }

    /// JSON has no dates or data, so the fixture writes them as `{"$date": seconds}` and
    /// `{"$data": "text"}`.
    private static func decoded(_ value: Any) -> Any {
        guard let tagged = value as? [String: Any] else { return value }
        if let seconds = tagged["$date"] as? Double { return Date(timeIntervalSince1970: seconds) }
        if let text = tagged["$data"] as? String { return Data(text.utf8) }
        return value
    }
}
