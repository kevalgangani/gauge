import AppKit
import Testing

@testable import ClipboardFeature

/// Pins what other apps find on the clipboard, on pasteboards of the tests' own.
@MainActor
@Suite struct ClipWritingTests {
    private func write(
        _ forms: [ClipForm], _ urls: [URL] = [], _ body: (NSPasteboard, Int?) throws -> Void
    ) rethrows {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("before", forType: .string)
        try body(board, Mac(board: board).write(forms, urls))
    }

    private let own = ClipForm(type: ClipReader.ownType.rawValue, data: Data())

    @Test func allFormsAreOneItem() throws {
        let forms = [Clips.form(.string, " a\n"), Clips.form(.rtf, "{\\rtf1 a}"), own]
        write(forms) { board, count in
            #expect(count == board.changeCount)
            #expect(board.pasteboardItems?.count == 1)
            #expect(board.string(forType: .string) == " a\n")
            #expect(board.data(forType: .rtf) == Data("{\\rtf1 a}".utf8))
            #expect(board.types?.contains(ClipReader.ownType) == true)
        }
    }

    @Test func eachFileIsAnItem() async throws {
        try await Clips.withFiles(["a b.txt", "ü.txt"]) { files in
            write([own], files) { board, _ in
                let found = board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
                #expect(found.map(\.lastPathComponent) == ["a b.txt", "ü.txt"])
                #expect(board.string(forType: .string) != "before")
                #expect(board.types?.contains(ClipReader.ownType) == true)
            }
        }
    }

    /// ``Paster`` counts its own by that.
    @Test func eachWriteIsOneChange() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let before = board.changeCount
        #expect(Mac(board: board).write([Clips.form(.string, "a"), own], []) == before + 1)
        #expect(board.changeCount == before + 1)
    }

    /// The recorder leaves alone what came from the history.
    @Test func whatGaugeWroteIsNotSavedAgain() {
        write([Clips.form(.string, "a"), own]) { board, _ in
            #expect(ClipReader().read(board, front: ClipSource(), rules: IgnoreRules()) == .skipped)
        }
    }
}
