import Foundation
import GaugeTestSupport
import Testing

/// Pins that the settings of the tests answer as real ones do, and stay in memory.
@Suite struct MemoryDefaultsTests {
    /// One value of each kind that Gauge saves, or that somebody could write with `defaults write`.
    private static var values: [String: Any] {
        [
            "YES": "YES", "no": "no", "True": "True", "text 1": "1", "text 0": "0", "Y": "Y", "word": "words",
            "empty": "",
            "12": "12", "-4": "-4", "+3": "+3", "007": "007", "3.7": "3.7", "12 GB": "12 GB", "space 5": " 5",
            "5 space": "5 ", "1e3": "1e3", "0x10": "0x10",
            "one": 1, "zero": 0, "minus": -1, "fraction": 2.5, "on": true, "off": false,
            "date": Date(timeIntervalSince1970: 1_000), "data": Data("abc".utf8), "words": ["a", "b"],
            "numbers": [1, 2],
            "mixed": ["a", 1], "dictionary": ["a": "b"], "nothing": [String](),
        ]
    }

    /// Everything a store says about `key`.
    private func answers(_ defaults: UserDefaults, _ key: String) -> [NSObject?] {
        [
            defaults.object(forKey: key) as? NSObject, defaults.string(forKey: key) as NSObject?,
            defaults.data(forKey: key) as NSObject?, defaults.array(forKey: key) as NSObject?,
            defaults.stringArray(forKey: key) as NSObject?, defaults.dictionary(forKey: key) as NSObject?,
            defaults.bool(forKey: key) as NSObject, defaults.integer(forKey: key) as NSObject,
            defaults.double(forKey: key) as NSObject, defaults.float(forKey: key) as NSObject,
        ]
    }

    /// The real answers come from defaults registered for this process, which are never saved.
    @Test(arguments: values.keys.sorted() + ["never saved"])
    func answersAsRealSettingsDo(key: String) {
        let prefix = "MemoryDefaultsTests."
        UserDefaults.standard.register(
            defaults: Dictionary(uniqueKeysWithValues: Self.values.map { (prefix + $0, $1) }))
        let store = TestDefaults()
        for (key, value) in Self.values { store.defaults.set(value, forKey: prefix + key) }
        #expect(answers(store.defaults, prefix + key) == answers(.standard, prefix + key))
    }

    @Test func theTypedSettersSaveWhatTheGettersRead() {
        let defaults = TestDefaults().defaults
        defaults.set(true, forKey: "a")
        #expect(defaults.object(forKey: "a") as? Bool == true)
        defaults.set(3, forKey: "a")
        #expect(defaults.integer(forKey: "a") == 3)
        defaults.set(1.5, forKey: "a")
        #expect(defaults.object(forKey: "a") as? Double == 1.5)
        defaults.set(Float(0.5), forKey: "a")
        #expect(defaults.float(forKey: "a") == 0.5)
        defaults.set(nil, forKey: "a")
        #expect(defaults.object(forKey: "a") == nil)
        defaults.set("b", forKey: "a")
        defaults.removeObject(forKey: "a")
        #expect(defaults.string(forKey: "a") == nil)
    }

    /// None of it reaches the settings of the process, or of another test.
    @Test func everyStoreIsItsOwn() {
        let first = TestDefaults(["MemoryDefaultsTests.owner": "first"])
        let second = TestDefaults()
        first.defaults.set(1, forKey: "MemoryDefaultsTests.count")
        for key in ["MemoryDefaultsTests.owner", "MemoryDefaultsTests.count"] {
            #expect(first.defaults.object(forKey: key) != nil)
            #expect(second.defaults.object(forKey: key) == nil)
            #expect(UserDefaults.standard.object(forKey: key) == nil)
        }
    }

    @Test func registeredDefaultsAreNotSaved() {
        let store = TestDefaults(["saved": 1])
        store.defaults.register(defaults: ["saved": 2, "registered": 3])
        #expect(store.defaults.integer(forKey: "saved") == 1)
        #expect(store.defaults.integer(forKey: "registered") == 3)
        #expect(store["saved"] as? Int == 1 && store["registered"] == nil)
        #expect(store.defaults.dictionaryRepresentation().count == 2)
        store.cleanUp()
        #expect(store.defaults.persistentDomain(forName: store.name) == nil)
        #expect(store.defaults.integer(forKey: "saved") == 2)
    }

    /// Saving what isn't a property list is a mistake the app would crash on, so tests do too.
    @Test func whatCannotBeSavedStopsTheTest() async {
        await #expect(processExitsWith: .failure) { TestDefaults().defaults.set(NSObject(), forKey: "a") }
    }
}
