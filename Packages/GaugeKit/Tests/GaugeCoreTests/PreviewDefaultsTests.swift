import Foundation
import GaugeCore
import Testing

/// Pins that the settings of the previews keep what is saved, and keep it to themselves.
@Suite struct PreviewDefaultsTests {
    @Test func whatIsSavedStaysInMemory() {
        let (first, second) = (PreviewDefaults.empty(), PreviewDefaults.empty())
        let keys = ["flag", "count", "share", "small", "name", "list"].map { "PreviewDefaultsTests." + $0 }
        first.register(defaults: [keys[0]: false, keys[1]: 1])
        #expect(first.integer(forKey: keys[1]) == 1)
        first.set(true, forKey: keys[0])
        first.set(2, forKey: keys[1])
        first.set(0.5, forKey: keys[2])
        first.set(Float(0.25), forKey: keys[3])
        first.set("a", forKey: keys[4])
        first.set(["b"], forKey: keys[5])
        #expect(first.bool(forKey: keys[0]) && first.integer(forKey: keys[1]) == 2)
        #expect(first.double(forKey: keys[2]) == 0.5 && first.float(forKey: keys[3]) == 0.25)
        #expect(first.string(forKey: keys[4]) == "a" && first.stringArray(forKey: keys[5]) == ["b"])
        for key in keys {
            #expect(second.object(forKey: key) == nil && UserDefaults.standard.object(forKey: key) == nil)
        }
        first.set(nil, forKey: keys[4])
        first.removeObject(forKey: keys[1])
        #expect(first.string(forKey: keys[4]) == nil && first.integer(forKey: keys[1]) == 1)
    }
}
