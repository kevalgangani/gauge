import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

/// Pins that nobody sees the menus that the tests open to choose something.
@Suite(.showsNothing, .survivesRunLoopStops) @MainActor struct MenuChoiceTests {
    @Test func aMenuIsChosenFromUnseen() async throws {
        let page = HostedView(form: MenuHost())
        defer { page.window.close() }
        let button = try #require(
            try await page.elements().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        let screen = MenusOnScreen()
        button.choose("Slow") { button.text == "Slow" }
        screen.stop()
        #expect(button.text == "Slow")
        #expect(!screen.alphas.isEmpty && screen.alphas.allSatisfy { $0 == 0 }, "\(screen.alphas)")
        // Other windows are as before.
        page.window.alphaValue = 0.5
        #expect(page.window.alphaValue == 0.5)
    }
}

private struct MenuHost: View {
    @State private var speed = "Fast"

    var body: some View {
        Picker(selection: $speed) {
            ForEach(["Fast", "Slow"], id: \.self) { Text(verbatim: $0) }
        } label: {
            Text(verbatim: "Speed")
        }
    }
}

/// How opaque this process's menus are, as macOS itself says: looked up all the time, while one is open too.
@MainActor
private final class MenusOnScreen {
    private(set) var alphas: [Double] = []
    private var timer: Timer?

    init() {
        let timer = Timer(timeInterval: 0.005, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // A menu has a run loop of its own.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() { timer?.invalidate() }

    private func look() {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        alphas += windows.filter {
            $0[kCGWindowOwnerPID as String] as? Int32 == getpid()
                && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }.compactMap { $0[kCGWindowAlpha as String] as? Double }
    }
}
