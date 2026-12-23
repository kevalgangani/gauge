import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

/// Pins that saved JSON keeps every entry that still reads, and keeps a copy of data that
/// didn't fully read instead of letting the next save destroy it.
@Suite struct StoredJSONTests {
    private struct Item: Codable, Equatable {
        let name: String
        let size: Int
    }

    @Test func nothingSavedIsEmptyAndQuarantinesNothing() throws {
        let (d, _) = try testDefaults()
        #expect(StoredJSON.dictionary(Item.self, forKey: "k", in: d).isEmpty)
        #expect(StoredJSON.array(Item.self, forKey: "k", in: d).isEmpty)
        #expect(d.data(forKey: "k.unreadable") == nil)
    }

    @Test func oneBadEntryKeepsTheRest() throws {
        let (d, _) = try testDefaults()
        let data = Data(#"{"a":{"name":"A","size":1},"b":{"name":"B"}}"#.utf8)
        d.set(data, forKey: "k")
        #expect(StoredJSON.dictionary(Item.self, forKey: "k", in: d) == ["a": Item(name: "A", size: 1)])
        #expect(d.data(forKey: "k.unreadable") == data)
    }

    @Test func arrayKeepsOrderAndDropsOnlyBadEntries() throws {
        let (d, _) = try testDefaults()
        d.set(Data(#"[{"name":"A","size":1},7,{"name":"C","size":3}]"#.utf8), forKey: "k")
        #expect(StoredJSON.array(Item.self, forKey: "k", in: d).map(\.name) == ["A", "C"])
        #expect(d.data(forKey: "k.unreadable") != nil)
    }

    @Test func unreadableDataIsKeptAside() throws {
        let (d, _) = try testDefaults()
        let data = Data("not json".utf8)
        d.set(data, forKey: "k")
        #expect(StoredJSON.dictionary(Item.self, forKey: "k", in: d).isEmpty)
        #expect(d.data(forKey: "k.unreadable") == data)
    }

    @Test func cleanDataQuarantinesNothing() throws {
        let (d, _) = try testDefaults()
        d.set(try JSONEncoder().encode(["a": Item(name: "A", size: 1)]), forKey: "k")
        #expect(StoredJSON.dictionary(Item.self, forKey: "k", in: d).count == 1)
        #expect(d.data(forKey: "k.unreadable") == nil)
    }

    @Test func knownDeviceWithoutKindStillReads() throws {
        let device = try JSONDecoder().decode(KnownDevice.self, from: Data(#"{"name":"Mouse"}"#.utf8))
        #expect(device == KnownDevice(name: "Mouse", kind: ""))
    }
}
