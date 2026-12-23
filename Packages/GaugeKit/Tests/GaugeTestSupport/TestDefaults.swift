import Foundation

/// A new, empty store with a unique name, removed when `cleanUp` runs, so no test sees the user's
/// settings or another test's.
public struct TestDefaults {
    /// The empty store.
    public let defaults: UserDefaults

    /// The suite name, to open the same store again. It is a path in the temporary folder:
    /// macOS keeps a plist for every named suite, even after its domain is removed, and this way
    /// none is left in ~/Library/Preferences.
    public let name = FileManager.default.temporaryDirectory
        .appending(path: "gauge-test-\(UUID().uuidString)")
        .path(percentEncoded: false)

    /// Opens a store that no one has used.
    public init() {
        guard let defaults = UserDefaults(suiteName: name) else { fatalError("No defaults domain \(name)") }
        self.defaults = defaults
    }

    /// Empties the store and removes its file, if one was written.
    public func cleanUp() {
        defaults.removePersistentDomain(forName: name)
        // There is no file when macOS never wrote one, so a failure here is expected.
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }
}
