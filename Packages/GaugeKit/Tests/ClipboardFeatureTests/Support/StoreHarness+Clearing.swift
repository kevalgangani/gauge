import Foundation

@testable import ClipboardFeature

/// What a clearing leaves beside the database.
extension StoreHarness {
    /// Notes a clearing of all that is there, as if Gauge had ended before the deletion.
    func noteClearing() throws {
        let database = try database()
        try ClipSchema.identify(as: .random(in: 1 ... .max), in: database)
        try files.noteClearing(
            ClipFiles.Clearing(
                database: try database.scalarInteger(ClipSchema.identity) ?? 0,
                number: (try database.scalarInteger(ClipSchema.lastClearing) ?? 0) + 1,
                highest: try database.scalarInteger("SELECT MAX(id) FROM clips") ?? 0))
    }

    /// Whether the note can't be changed or removed.
    func keepNote(_ isKept: Bool) throws {
        try FileManager.default.setAttributes([.immutable: isKept], ofItemAtPath: files.note.path)
    }

    func setFolderMode(_ mode: Int) {
        try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: directory.path)
    }
}
