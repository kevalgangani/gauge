import Foundation

/// An empty settings domain for one test, removed when the test lets go of it, so no test sees
/// the user's settings or another test's.
final class TestDefaults {
    let defaults: UserDefaults
    private let name = "io.github.gauge.switcher-tests.\(UUID().uuidString)"

    init(_ values: [String: Any] = [:]) {
        guard let defaults = UserDefaults(suiteName: name) else { fatalError("No defaults domain \(name)") }
        self.defaults = defaults
        for (key, value) in values { defaults.set(value, forKey: key) }
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
    }

    /// What is saved under `key` by the test itself, not a default from elsewhere.
    subscript(key: String) -> Any? { defaults.persistentDomain(forName: name)?[key] }
}
