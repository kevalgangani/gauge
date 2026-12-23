import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

@Suite struct UserDefaultsFlagTests {
    @Test func readsBoolsStringsAndNumbersAndFallsBackWhenMissing() throws {
        let defaults = TestDefaults().defaults
        #expect(defaults.flag(forKey: "missing", default: true))
        #expect(!defaults.flag(forKey: "missing", default: false))
        // A launch argument such as `-key YES` arrives as the string "YES".
        defaults.set("YES", forKey: "yes")
        defaults.set("NO", forKey: "no")
        defaults.set(1, forKey: "one")
        defaults.set(false, forKey: "false")
        #expect(defaults.flag(forKey: "yes", default: false))
        #expect(!defaults.flag(forKey: "no", default: true))
        #expect(defaults.flag(forKey: "one", default: false))
        #expect(!defaults.flag(forKey: "false", default: true))
    }
}
