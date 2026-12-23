import Foundation
import GaugeTestSupport

/// A new ``TestDefaults`` store and its name. Callers clear it with
/// `removePersistentDomain(forName:)` when the test ends. `throws` keeps their `try` valid.
func testDefaults() throws -> (UserDefaults, String) {
    let store = TestDefaults()
    return (store.defaults, store.name)
}
