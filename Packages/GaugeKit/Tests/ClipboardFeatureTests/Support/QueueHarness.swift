import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The whole tool with a made-up Mac, and the panel's model that shares its paster. It is on, and no window shows.
@MainActor
struct QueueHarness {
    let panel: PanelHarness
    let tool: Clipboard
    let queue: PasteQueue
    let desktop: MadeUpDesktop

    var mac: MadeUpMac { panel.mac }
    var store: StoreHarness { panel.store }

    static func run(
        helper: PictureHelper = PictureHelper(program: nil), _ body: @MainActor (QueueHarness) async throws -> Void
    ) async throws {
        try await PanelHarness.run(helper: helper) { panel in
            let desktop = MadeUpDesktop()
            let tool = Clipboard(
                settings: panel.settings, recorder: panel.recorder, paster: panel.model.paster,
                desktop: PanelDesktop(takeKeys: { _ in }), queueDesktop: desktop.desktop, helper: helper,
                readText: { _ in nil })
            guard let queue = tool.queue else { return }
            tool.connect(panel.model)
            panel.settings.isEnabled = true
            tool.apply()
            try await body(QueueHarness(panel: panel, tool: tool, queue: queue, desktop: desktop))
            panel.store.letGo()
            tool.isEnabled = false
            await panel.recorder.cleaning?.value
        }
    }

    /// Copies `text` in another app, and has the recorder look.
    func copy(_ text: String) async {
        store.wait(1)
        mac.copy(text)
        await panel.recorder.check()
    }

    /// Opens the box and copies each of `texts`.
    func line(up texts: String...) async {
        queue.isOpen = true
        for text in texts { await copy(text) }
    }

    /// Saves each of `copied` and puts it into the queue.
    func add(_ copied: Copied...) async throws {
        for one in copied { queue.add([try await store.store.save(one)]) }
    }

    func entry(_ place: Int) throws -> PasteQueue.Entry { try #require(queue.entries.dropFirst(place).first) }

    /// What the rows are of.
    var texts: [String] { queue.entries.map(\.clip.excerpt) }
    /// What was put on the clipboard.
    var written: [String] { panel.written }
    /// What was done to paste, without the looks at the keys.
    var log: [String] { mac.log.filter { $0 != "released" } }
    var presses: Int { mac.log.filter { $0 == "press" }.count }
    var notices: [ClipboardNotice] { panel.requests.notices }
}

/// Screens that the test sets, on which nothing shows.
@MainActor
final class MadeUpDesktop {
    /// The size of a small laptop, without its menu bar and Dock.
    static let first = QueueDesktop.Screen(id: 1, visible: CGRect(x: 0, y: 70, width: 1_280, height: 700))
    static let second = QueueDesktop.Screen(id: 2, visible: CGRect(x: 1_280, y: 0, width: 1_920, height: 1_055))

    var screens = [first, second]
    var withPointer: QueueDesktop.Screen? = first
    private(set) var shown = 0
    private(set) var isPressed = false
    var now = ContinuousClock.now
    /// What waits for the mouse button.
    private var held: [@MainActor () -> Void] = []
    let center = NotificationCenter()

    var desktop: QueueDesktop {
        QueueDesktop(
            screens: { self.screens }, screenWithPointer: { self.withPointer }, show: { _ in self.shown += 1 },
            isPressed: { self.isPressed }, now: { self.now }, whenReleased: { self.held.append($0) }, center: center)
    }

    /// The user drags `window` by its title to this place, and lets go unless `isHeld`.
    func drag(_ window: NSWindow, to place: CGPoint, isHeld: Bool = false) {
        isPressed = true
        window.setFrameOrigin(place)
        if !isHeld { release() }
    }

    /// Something else than the user moves `window`, as macOS off a screen that goes away: no button is down.
    func move(_ window: NSWindow, to place: CGPoint) {
        window.setFrameOrigin(place)
        release()
    }

    func release() {
        isPressed = false
        let held = held
        self.held = []
        for action in held { action() }
    }

    func changeScreens(to screens: [QueueDesktop.Screen]) {
        self.screens = screens
        center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
}
