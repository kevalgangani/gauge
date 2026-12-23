import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins the tiles a style or a look is picked from: for VoiceOver they are a radio group, and the
/// arrow keys move the choice.
@Suite(.survivesRunLoopStops) @MainActor struct PicturePickerTests {
    private let model = PickerModel()

    @Test func voiceOverHasARadioGroup() throws {
        let (window, root) = AccessibilityElement.host(PickerHost(model: model))
        defer { window.close() }
        #expect(root.first(.radioGroup, label: "Style") != nil)
        let buttons = root.all.filter { $0.role == NSAccessibility.Role.radioButton.rawValue }
        #expect(buttons.map(\.label) == ["one", "two", "three", "four", "five"])
        #expect(buttons.map(\.text) == ["1", "0", "0", "0", "0"])
        #expect(buttons.map(\.isEnabled) == [true, true, false, true, true])
        // The tiles themselves are only pictures of it.
        #expect(root.first(.button) == nil)
        buttons[3].press()
        #expect(model.selected == "four")
    }

    /// In other languages a name can need a second line.
    @Test func aLongNameIsNotCut() {
        func height(_ name: String) -> CGFloat {
            let picker = PicturePicker(
                Text(verbatim: "Style"), choices: [PickerHost.Choice(id: name)], selected: name, columns: 1,
                name: { Text(verbatim: $0.id) }, select: { _ in }, picture: { _ in Color.gray })
            return NSHostingView(rootView: picker.frame(width: 100)).fittingSize.height
        }
        let line = NSHostingView(rootView: Text(verbatim: "A").font(.callout)).fittingSize.height
        #expect(height("App-Symbole und Fensterbilder") - height("Symbole") >= line - 1)
    }

    /// Five tiles in rows of three; the third can't be picked.
    @Test func arrowsMoveTheChoicePastWhatCannotBePicked() {
        let layout = PicturePickerLayout(count: 5, columns: 3, unavailable: [2])
        let reached = { (direction: MoveCommandDirection) in (0..<5).map { layout.index(from: $0, towards: direction) }
        }
        #expect(reached(.right) == [1, 3, 3, 4, nil])
        #expect(reached(.left) == [nil, 0, 1, 1, 3])
        #expect(reached(.down) == [3, 4, nil, nil, nil])
        #expect(reached(.up) == [nil, nil, nil, 0, 1])
    }

    /// The tiles run from right to left there, and the arrow keys go where they point.
    @Test func fromRightToLeftTheLeftArrowGoesOn() {
        let layout = PicturePickerLayout(count: 5, columns: 3, unavailable: [2], direction: .rightToLeft)
        let reached = { (direction: MoveCommandDirection) in
            (0..<5).map { layout.index(from: $0, towards: direction) }
        }
        #expect(reached(.left) == [1, 3, 3, 4, nil])
        #expect(reached(.right) == [nil, 0, 1, 1, 3])
        #expect(reached(.down) == [3, 4, nil, nil, nil])
        #expect(reached(.up) == [nil, nil, nil, 0, 1])
    }

    /// With nothing picked yet, or something that is no tile any more, the keys must still lead in.
    @Test func withoutAChoiceTheArrowsStartAtAnEnd() {
        let layout = PicturePickerLayout(count: 5, columns: 3, unavailable: [0, 4])
        let reached = { (direction: MoveCommandDirection) in layout.index(from: nil, towards: direction) }
        #expect([reached(.right), reached(.down)] == [1, 1])
        #expect([reached(.left), reached(.up)] == [3, 3])
        let mirrored = PicturePickerLayout(count: 5, columns: 3, unavailable: [], direction: .rightToLeft)
        #expect(mirrored.index(from: nil, towards: .left) == 0)
        #expect(mirrored.index(from: nil, towards: .right) == 4)
        #expect(PicturePickerLayout(count: 0, columns: 3, unavailable: []).index(from: nil, towards: .right) == nil)
    }

    @Test func fewerThanOneColumnAreOne() {
        let layout = PicturePickerLayout(count: 3, columns: 0, unavailable: [])
        #expect(layout.index(from: 0, towards: .down) == 1)
        #expect(layout.index(from: 1, towards: .up) == 0)
        func height(columns: Int) -> CGFloat {
            let picker = PicturePicker(
                Text(verbatim: "Style"), choices: ["one", "two"].map(PickerHost.Choice.init), selected: nil,
                columns: columns, name: { Text(verbatim: $0.id) }, select: { _ in }, picture: { _ in Color.gray })
            return NSHostingView(rootView: picker.frame(width: 100)).fittingSize.height
        }
        #expect(height(columns: 0) == height(columns: 1))
    }

    @Test func aRowUpOntoATileThatCannotBePickedStays() {
        #expect(PicturePickerLayout(count: 6, columns: 3, unavailable: [2]).index(from: 5, towards: .up) == nil)
    }
}

@MainActor @Observable
private final class PickerModel {
    var selected = "one"
}

private struct PickerHost: View {
    struct Choice: Identifiable {
        let id: String
    }

    @Bindable var model: PickerModel

    var body: some View {
        PicturePicker(
            Text(verbatim: "Style"), choices: ["one", "two", "three", "four", "five"].map(Choice.init),
            selected: model.selected, unavailable: ["three"], columns: 3, name: { Text(verbatim: $0.id) },
            select: { model.selected = $0.id }, picture: { _ in Color.gray })
    }
}
