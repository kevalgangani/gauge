import Foundation

/// A note beside the database that the user cleared the history. It is there from before anything is deleted until
/// nothing of it is left in the database's file, so the next start of Gauge knows without opening that.
extension ClipFiles {
    /// A clearing that was asked for, and may not have begun.
    struct Clearing: Equatable {
        /// The random number of the database it is about. In any other it deletes nothing.
        let database: Int64
        /// Each one of a database has a higher number than those before. The database has the highest that was carried
        /// out, for good, so a note that can't be taken away does nothing again.
        let number: Int64
        /// The highest id there was then. What came later isn't cleared.
        let highest: Int64

        /// What is in the note, for good: a version 2 would have another form.
        var text: String { "Gauge clearing 1 \(database) \(number) \(highest)" }  // not a text: it is never shown
    }

    /// Where it is. It moves with the history it is about.
    var note: URL { directory.appendingPathComponent("Clipboard.clearing") }

    /// Whether a clearing isn't finished.
    var hasClearing: Bool { Self.type(of: note) == .typeRegular }

    /// The one that may not have begun; nil when the deletion is done, or when nothing is known of one.
    var clearing: Clearing? {
        guard hasClearing, let text = try? String(contentsOf: note, encoding: .utf8) else { return nil }
        return Clearing(text: text)
    }

    /// Notes `clearing` before it begins, or with nil that only the rest of it is to be done. It is on the disk when
    /// this returns.
    func noteClearing(_ clearing: Clearing?) throws {
        if let type = Self.type(of: note), type != .typeRegular {
            try FileManager.default.removeItem(atPath: note.path)
        }
        try Data((clearing?.text ?? "").utf8).write(to: note, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: note.path)
        try Self.flush(note)
    }

    /// Takes the note away: nothing is left to do.
    func endClearing() { if hasClearing { Self.remove(note) } }
}

extension ClipFiles.Clearing {
    /// Nil for anything but exactly the form of ``text``, as it deletes the history.
    init?(text: String) {
        let numbers = text.split(separator: " ").suffix(3).compactMap { Int64($0) }
        guard numbers.count == 3 else { return nil }
        self.init(database: numbers[0], number: numbers[1], highest: numbers[2])
        guard self.text == text, number > 0, number < .max else { return nil }
    }
}
