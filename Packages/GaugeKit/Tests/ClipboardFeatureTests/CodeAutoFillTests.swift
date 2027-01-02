import AppKit
import GaugeTestSupport
import Testing

/// Pins that macOS opens nothing for one-time codes beside a text field. Since macOS 26 it has a window ready for each
/// field with the keyboard, unless Info.plist says otherwise, and shows it once the field is turned off and on again.
/// The dialog of a collection does that when it has saved a name.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops) struct CodeAutoFillTests {
    @Test func aFieldThatIsTurnedOnAgainOpensNothing() async throws {
        let window = ActiveApp.Window(
            contentRect: CGRect(x: 300, y: 300, width: 300, height: 60), styleMask: .titled, backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let field = NSTextField(string: "Work")
        field.frame = CGRect(x: 20, y: 20, width: 200, height: 24)
        window.contentView?.addSubview(field)
        ActiveApp.show(window)
        #expect(window.makeFirstResponder(field))
        // Its window is ready about 0.2 s later. The guard says when it is seen.
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(50))
            for isOn in [false, true] { field.isEnabled = isOn }
        }
    }
}
