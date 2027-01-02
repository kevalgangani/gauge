import Carbon.HIToolbox
import Foundation
import Testing

@testable import ClipboardFeature

/// Pins which key ⌘V is, with layouts every Mac has. No key is pressed.
@MainActor
@Suite struct KeyPresserTests {
    private func layout(_ id: String) throws -> Data {
        let wanted = ["TISPropertyInputSourceID": id] as CFDictionary
        let found = TISCreateInputSourceList(wanted, true)?.takeRetainedValue() as? [TISInputSource]
        return try #require(found?.first.flatMap(KeyPresser.layout))
    }

    @Test(arguments: [
        ("com.apple.keylayout.US", 9), ("com.apple.keylayout.Dvorak", 47),
        ("com.apple.keylayout.DVORAK-QWERTYCMD", 9), ("com.apple.keylayout.French", 9),
    ])
    func whereVIs(_ layout: String, _ code: Int) throws {
        #expect(KeyPresser.keyCode(for: "v", layout: try self.layout(layout)) == CGKeyCode(code))
    }

    /// A is where Q is on other keyboards.
    @Test func aFrenchKeyboardHasLettersElsewhere() throws {
        #expect(KeyPresser.keyCode(for: "a", layout: try layout("com.apple.keylayout.French")) == 12)
    }

    @Test func aCharacterWithoutAKeyHasNone() throws {
        #expect(KeyPresser.keyCode(for: "漢", layout: try layout("com.apple.keylayout.US")) == nil)
        #expect(KeyPresser.keyCode(for: "v", layout: Data()) == nil)
    }
}
