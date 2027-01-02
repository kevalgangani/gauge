import Foundation

/// Settings that live in memory only, for tests and previews. Nothing goes to macOS's settings service or the disk.
///
/// macOS keeps a file for every suite that is written, even once its domain is removed. The App
/// Switcher's tests alone had left 7,503 on the evening the service ran out of file handles and stopped
/// saving the settings of every app on the Mac. So no test or preview opens a suite; SwiftLint sees to it.
///
/// It answers as a real store does in all that Gauge uses: values keep their types, the typed getters
/// convert the same way (`MemoryDefaultsTests` compares them), and only what fits a property list can be
/// saved. It knows nothing of launch arguments or the system's global settings, and says nothing of
/// changes unless ``announcesChanges`` is set.
package final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    /// The name of its only domain.
    package let name: String
    /// Guards the values: `UserDefaults` can be used from any thread.
    private let lock = NSLock()
    private var saved: [String: Any] = [:]
    private var registered: [String: Any] = [:]
    /// Whether it posts `didChangeNotification` to the default center as the real one does: inside `set`,
    /// before that returns.
    package var announcesChanges = false

    /// Empty settings. Never nil in practice: macOS only refuses names that it uses itself.
    package init?(name: String = "gauge-preview") {
        self.name = name
        // Nil is the process's own domain, which is open anyway. Everything below keeps away from it.
        super.init(suiteName: nil)
    }

    // MARK: Values

    override package func object(forKey key: String) -> Any? {
        lock.withLock { saved[key] ?? registered[key] }
    }

    override package func set(_ value: Any?, forKey key: String) {
        guard let value else { return removeObject(forKey: key) }
        // The real one raises an exception.
        guard PropertyListSerialization.propertyList(value, isValidFor: .binary) else {
            preconditionFailure("UserDefaults can't save \(value) for \(key)")
        }
        lock.withLock { saved[key] = value }
        announce()
    }

    override package func removeObject(forKey key: String) {
        lock.withLock { saved[key] = nil }
        announce()
    }

    private func announce() {
        guard announcesChanges else { return }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: self)
    }

    // The other typed getters come through `object(forKey:)`. These two read text in ways of their own.
    override package func bool(forKey key: String) -> Bool {
        guard let text = object(forKey: key) as? String else { return super.bool(forKey: key) }
        return ["yes", "true", "1"].contains(text.lowercased())
    }

    override package func integer(forKey key: String) -> Int {
        guard let text = object(forKey: key) as? String else { return super.integer(forKey: key) }
        return Int(text.drop(while: \.isWhitespace)) ?? 0
    }

    // The typed setters of the real one may not come through `set(_: Any?)`.
    override package func set(_ value: Bool, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Int, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Float, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Double, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ url: URL?, forKey key: String) {
        // A plain `nil` ends up here.
        guard url == nil else { preconditionFailure("Gauge saves no URLs, so these settings can't either") }
        removeObject(forKey: key)
    }

    // MARK: Domains

    override package func register(defaults: [String: Any]) {
        lock.withLock { registered.merge(defaults) { $1 } }
    }

    override package func dictionaryRepresentation() -> [String: Any] {
        lock.withLock { registered.merging(saved) { $1 } }
    }

    override package func persistentDomain(forName domain: String) -> [String: Any]? {
        lock.withLock { domain == name && !saved.isEmpty ? saved : nil }
    }

    override package func setPersistentDomain(_ values: [String: Any], forName domain: String) {
        guard domain == name else { return }
        lock.withLock { saved = values }
    }

    override package func removePersistentDomain(forName domain: String) {
        setPersistentDomain([:], forName: domain)
    }

    override package func synchronize() -> Bool { true }
}
