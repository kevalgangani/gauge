import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// The history of a newer Gauge, which is moved aside.
extension ClipStoreRecoveryTests {
    private static let blob = UUID().uuidString

    private func makeNewer(_ harness: Harness) throws {
        try harness.database().execute("CREATE TABLE future(x); PRAGMA user_version = 99")
        let blobs = harness.directory.appending(path: "Blobs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        try Data([1]).write(to: blobs.appending(path: Self.blob))
    }

    /// It is laid out as it was, so a newer Gauge can use it again.
    private func expectAside(_ harness: Harness) async throws {
        try await harness.save("a")
        try await harness.store.clean(keepsFor: nil, limit: .max)
        #expect(try await harness.list() == ["a"])
        let folder = ClipStore.unsupportedFolderName
        let aside = try SQLiteDatabase(url: harness.directory.appending(path: "\(folder)/\(ClipStore.fileName)"))
        #expect(try aside.scalarInteger("PRAGMA user_version") == 99)
        #expect(try harness.files("\(folder)/Blobs") == [Self.blob])
        #expect(try harness.files("Blobs").isEmpty)
        #expect(try !harness.files("").contains("Clipboard.moving"))
    }

    @Test func aNewerFileIsMovedAside() async throws {
        try await Harness.run(prepare: makeNewer, expectAside)
    }

    /// `moved`: how far the move was when Gauge ended.
    @Test(arguments: [[], ["Clipboard.sqlite"], ["Clipboard.sqlite", "Blobs"]])
    func aMoveThatWasCutShortIsEnded(_ moved: [String]) async throws {
        try await Harness.run(
            prepare: { harness in
                try makeNewer(harness)
                let moving = harness.directory.appending(path: "Clipboard.moving", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: moving, withIntermediateDirectories: true)
                for name in moved {
                    try FileManager.default.moveItem(
                        at: harness.directory.appending(path: name), to: moving.appending(path: name))
                }
            }, expectAside)
    }

    @Test func clearingDeletesTheNewerOneToo() async throws {
        try await Harness.run(prepare: makeNewer) { harness in
            let beside = harness.directory.appending(path: "beside")
            try Data([1]).write(to: beside)
            try await harness.store.clear()
            let names = try harness.files("").filter { !$0.hasPrefix(ClipStore.fileName) }
            #expect(names == ["Blobs", "Previews", "beside"])
        }
    }
}
