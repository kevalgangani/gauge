import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// The lines of an item's menu that make the menu bar anew, chosen with events in the menu that macOS
/// opens: they take away the very item whose click is still going on. Nobody sees the menu.
@MainActor
@Suite(.showsNothing, .serialized)
final class StatusItemMenuEventTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let controller: StatusBarController
    private let model: SettingsModel
    /// Whether AppKit is inside the click that opened the menu.
    private var isInClick = false
    /// Whether it was when the menu bar was made anew, each time.
    private var changedInClick: [Bool] = []

    init() {
        let features: [any Feature] = [MainFeature(itemIDs: ["main", "second"])]
        let sampler = Sampler(interval: .seconds(60))
        controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: QuietActivator())
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        model.serveMenuBar()
        controller.openMenu = { [unowned self] item in
            isInClick = true
            NSWindow.whileTransparent { _ = item.button?.performClick(nil) }
            isInClick = false
        }
        let actions = controller.itemActions
        controller.itemActions.hide = { [unowned self] in
            changedInClick.append(isInClick)
            actions.hide($0)
        }
        controller.itemActions.choose = { [unowned self] in
            changedInClick.append(isInClick)
            actions.choose($0, $1)
        }
    }

    /// Opens the menu of the item `id` and chooses the line that `path` leads to.
    private func choose(_ path: [String], inMenuOf id: String) throws {
        let button = try #require(controller.entries[id]?.statusItem.button)
        let keys = MenuKeys(path: path)
        // As VoiceOver opens it: a click with the right button needs the pointer there.
        #expect(button.accessibilityCustomActions()?.first?.handler?() == true)
        #expect(keys.isDone, "\(path)")
    }

    @Test func aStyleIsChangedAndTheItemsAreHiddenOneAfterTheOther() async throws {
        controller.reload()
        await controller.waitForItems()
        try choose(["Change Style", "Graph"], inMenuOf: "main")
        #expect(await waitUntil { changedInClick.count == 1 })
        #expect(settings.style(itemID: "main", default: .value) == .graph)
        for (id, left) in [("main", ["second"]), ("second", [])] {
            try choose(["Hide Item"], inMenuOf: id)
            #expect(await waitUntil { controller.displayedItemIDs == left })
            await controller.waitForItems()
        }
        #expect(controller.entries.isEmpty && controller.fallback != nil)
        #expect(changedInClick == [false, false, false])
    }
}

/// Goes through the next menu that opens with the arrow keys and Return, sent to the app as macOS does.
@MainActor
private final class MenuKeys {
    private enum Key: UInt16 {
        case down = 125
        case right = 124
        case enter = 36
        var characters: String {
            switch self {
            case .down: "\u{F701}"
            case .right: "\u{F703}"
            case .enter: "\r"
            }
        }
    }

    private var path: [String]
    private var menu: NSMenu?
    private var timer: Timer?
    private var presses = 0

    /// Whether the whole path was chosen.
    private(set) var isDone = false

    init(path: [String]) {
        self.path = path
        NotificationCenter.default.addObserver(
            self, selector: #selector(didBegin), name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    @objc private func didBegin(_ note: Notification) {
        guard timer == nil else { return }
        menu = note.object as? NSMenu
        // The menu's tracking has a run loop of its own.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func step() {
        guard let menu, let wanted = path.first, presses < 100 else {
            timer?.invalidate()
            if !isDone { self.menu?.cancelTrackingWithoutAnimation() }
            return
        }
        presses += 1
        guard let chosen = menu.highlightedItem, chosen.title == wanted else { return press(.down) }
        path.removeFirst()
        if let submenu = chosen.submenu {
            self.menu = submenu
            press(.right)
        } else {
            isDone = true
            timer?.invalidate()
            press(.enter)
        }
    }

    private func press(_ key: Key) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0, context: nil, characters: key.characters,
                charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.rawValue)
            if let event { NSApp.postEvent(event, atStart: false) }
        }
    }
}
