import Foundation
import GaugeCore

/// Empty settings for one test, in memory only, so no test sees the user's settings or another test's.
/// They are gone when the test lets go of them.
public struct TestDefaults {
    /// The settings.
    public let defaults: UserDefaults
    /// The name of their domain.
    public let name: String

    /// Creates settings with `values` saved in them. With `announcesChanges` each later change is announced to
    /// `NotificationCenter.default`, inside `set`, as macOS does it.
    public init(_ values: [String: Any] = [:], name: String = "gauge-test", announcesChanges: Bool = false) {
        self.name = name
        let memory = MemoryDefaults(name: name)!  // swiftlint:disable:this force_unwrapping
        defaults = memory
        for (key, value) in values { defaults.set(value, forKey: key) }
        memory.announcesChanges = announcesChanges
    }

    /// What is saved under `key`, not what is only registered as its default.
    public subscript(key: String) -> Any? { defaults.persistentDomain(forName: name)?[key] }

    /// Removes everything saved.
    public func cleanUp() {
        defaults.removePersistentDomain(forName: name)
    }
}

/// New ``TestDefaults`` and the name of their domain.
///
/// There is nothing to clean up. The name is for `persistentDomain(forName:)`, and `throws` keeps the
/// `try` of the many callers valid.
public func testDefaults(_ test: String = #function, variant: String = "") throws -> (UserDefaults, String) {
    let store = TestDefaults(name: "gauge-test.\(test)\(variant)")
    return (store.defaults, store.name)
}
