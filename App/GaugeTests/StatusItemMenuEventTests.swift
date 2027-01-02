import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// The lines of an item's menu that make the menu bar anew: they take away the very item whose click is still
/// going on.
///
/// The menu isn't opened, as everybody would see it: a line is chosen where macOS would open it. So this pins that
/// Gauge waits for the end of the click, and not what macOS does in one.
@MainActor
@Suite(.serialized)
final class StatusItemMenuEventTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let controller: StatusBarController
    private let model: SettingsModel
    /// The titles that lead to the line to choose in the next menu.
    private var path: [String] = []
    /// Whether that line was there.
    private var wasChosen = false
    /// Whether the click that opened the menu still goes on.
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
            wasChosen = choosePath(in: item.menu)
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

    /// Chooses the line at the end of ``path``, as a click on it does.
    private func choosePath(in menu: NSMenu?) -> Bool {
        var menu = menu
        for (index, title) in path.enumerated() {
            guard let line = menu?.indexOfItem(withTitle: title), line >= 0 else { return false }
            if index == path.count - 1 { menu?.performActionForItem(at: line) }
            menu = menu?.item(at: line)?.submenu
        }
        return !path.isEmpty
    }

    /// Opens the menu of the item `id` and chooses the line that `path` leads to.
    private func choose(_ path: [String], inMenuOf id: String) throws {
        let button = try #require(controller.entries[id]?.statusItem.button)
        (self.path, wasChosen) = (path, false)
        // As VoiceOver opens it: a click with the right button needs the pointer there.
        #expect(button.accessibilityCustomActions()?.first?.handler?() == true)
        #expect(wasChosen, "\(path)")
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
