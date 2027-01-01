import Foundation

/// A note beside the database that the user cleared the history. It is there from before anything is deleted until
/// nothing of it is left in the database's file, so the next start of Gauge knows without opening that.
extension ClipFiles {
    /// A clearing that was asked for, and may not have begun.
    struct Clearing: Equatable {
        /// The highest id there was then. What came later isn't cleared.
        let highest: Int64
        /// Tells it from any other. The database has the same once the deletion is done.
        let token: Int64
    }

    /// Where it is. It moves with the history it is about.
    var note: URL { directory.appendingPathComponent("Clipboard.clearing") }

    /// Whether a clearing isn't finished.
    var hasClearing: Bool { Self.type(of: note) == .typeRegular }

    /// The one that may not have begun; nil when the deletion is done, or when nothing is known of one.
    var clearing: Clearing? {
        guard hasClearing, let text = try? String(contentsOf: note, encoding: .utf8) else { return nil }
        let numbers = text.split(separator: " ").compactMap { Int64($0) }
        return numbers.count == 2 ? Clearing(highest: numbers[0], token: numbers[1]) : nil
    }

    /// Notes `clearing` before it begins, or with nil that only the rest of it is to be done. It is on the disk when
    /// this returns.
    func noteClearing(_ clearing: Clearing?) throws {
        if let type = Self.type(of: note), type != .typeRegular {
            try FileManager.default.removeItem(atPath: note.path)
        }
        let text = clearing.map { "\($0.highest) \($0.token)" } ?? ""
        try Data(text.utf8).write(to: note, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: note.path)
        try Self.flush(note)
    }

    /// Takes the note away: nothing is left to do.
    func endClearing() { if hasClearing { Self.remove(note) } }
}
