import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Pins what a click on a tool's menu bar icon does, and how the icon looks while the tool is dimmed.
@MainActor
@Suite(.showsNothing, .serialized)
final class ToolClickTests {
    private let tool = PlainTool(menuBarID: "tool.second")
    private let controller: StatusBarController
    private let activator = QuietActivator()
    /// How often the tool's primary action ran.
    private var ran = 0
    /// The menus that opened.
    private var opened: [NSMenu] = []

    init() {
        controller = StatusBarController(
            features: [OrderItemsFeature(itemIDs: ["cpu"])], settings: SettingsStore(defaults: TestDefaults().defaults),
            sampler: Sampler(), activator: activator)
        controller.openMenu = { [unowned self] in opened.append(contentsOf: [$0.menu].compactMap(\.self)) }
    }

    /// Puts the tools' icons in the menu bar and returns the one of ``tool``.
    private func show(with others: [PlainTool] = []) throws -> NSStatusItem {
        controller.tools = others + [tool]
        controller.reload()
        return try #require(controller.toolItems["tool.second"]?.statusItem)
    }

    private func click(
        _ statusItem: NSStatusItem, _ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []
    ) throws {
        let button = try #require(statusItem.button)
        try HandledClick.handle(type, flags: flags)
        button.sendAction(try #require(button.action), to: button.target)
    }

    @Test func aClickRunsThePrimaryAction() throws {
        tool.primaryAction = { self.ran += 1 }
        let statusItem = try show()
        // With a menu of its own, macOS would open that at every click.
        #expect(statusItem.menu == nil)
        try click(statusItem, .leftMouseUp)
        #expect(ran == 1)
        #expect(opened.isEmpty)
    }

    @Test func aRightOrControlClickOpensTheMenu() throws {
        tool.primaryAction = { self.ran += 1 }
        let statusItem = try show()
        try click(statusItem, .rightMouseUp)
        try click(statusItem, .leftMouseUp, flags: .control)
        #expect(opened.count == 2)
        #expect(ran == 0)
        // macOS has the delegate fill it as it opens.
        let item = try #require(controller.toolItems["tool.second"])
        for menu in opened {
            #expect(menu.delegate === item)
            item.menuNeedsUpdate(menu)
            #expect(menu.items.map(\.title) == ["Gauge Settings"])
        }
        // The menu is only there for that click.
        #expect(statusItem.menu == nil)
        try click(statusItem, .leftMouseUp)
        #expect(opened.count == 2)
        #expect(ran == 1)
    }

    @Test func theButtonReactsToBothClicks() throws {
        tool.primaryAction = {}
        let button = try #require(try show().button)
        let mask = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: .rightMouseUp)))
        #expect(mask == [.leftMouseUp, .rightMouseUp])
    }

    /// A click on a tool's icon doesn't count as one outside an open dropdown, which stays open otherwise.
    @Test(arguments: [true, false])
    func aClickClosesAnOpenDropdownFirst(hasPrimaryAction: Bool) async throws {
        var openWhenRun: Bool?
        if hasPrimaryAction { tool.primaryAction = { openWhenRun = self.controller.entries["cpu"]?.popover.isOpen } }
        let statusItem = try show()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "cpu")
        #expect(await waitUntil { self.controller.shownDropdownIDs == ["cpu"] })
        if hasPrimaryAction {
            try click(statusItem, .leftMouseUp)
            #expect(openWhenRun == false)
        } else {
            // What macOS tells the delegate just before it draws the menu.
            let menu = try #require(statusItem.menu)
            menu.delegate?.menuWillOpen?(menu)
        }
        #expect(await waitUntil { !self.controller.isAnyDropdownOpen })
    }

    /// As the history does, which opens over other apps: the app before the dropdown has to be known at once, and
    /// not only when the dropdown is gone.
    @Test(arguments: [true, false])
    func aToolCanGiveTheFocusBackFirst(byIcon: Bool) async throws {
        var given: pid_t?
        tool.primaryAction = { given = self.controller.giveBackFocus() }
        let statusItem = try show()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "cpu")
        #expect(await waitUntil { self.controller.shownDropdownIDs == ["cpu"] })
        activator.previous = 501
        // A click closes the dropdown before it runs the tool. A shortcut doesn't.
        if byIcon { try click(statusItem, .leftMouseUp) } else { tool.primaryAction?() }
        #expect(given == 501)
        #expect(controller.entries["cpu"]?.popover.isOpen == false)
        #expect(await waitUntil { !self.controller.isAnyDropdownOpen })
        #expect(controller.giveBackFocus() == nil)
    }

    /// VoiceOver has no right click.
    @Test func voiceOverCanOpenTheMenu() throws {
        tool.primaryAction = { self.ran += 1 }
        let action = try #require(try show().button?.accessibilityCustomActions()?.first)
        #expect(action.name == "Show Menu")
        #expect(action.handler?() == true)
        #expect(opened.count == 1)
        #expect(ran == 0)
    }

    /// macOS opens the menu that a status item has, whichever button is pressed.
    @Test func withoutAPrimaryActionAClickOpensTheMenu() throws {
        let statusItem = try show()
        let menu = try #require(statusItem.menu)
        #expect(menu.delegate === controller.toolItems["tool.second"])
        #expect(statusItem.button?.accessibilityCustomActions()?.isEmpty ?? true)
    }

    @Test func aDimmedToolLooksDisabled() async throws {
        let button = try #require(try show().button)
        let created = controller.creationLog
        var (reloads, listings) = (0, 0)
        controller.onShownModulesChange = { _, _ in reloads += 1 }
        controller.onItemsChange = { listings += 1 }
        #expect(!button.appearsDisabled)
        tool.isMenuBarDimmed = true
        #expect(await waitUntil { button.appearsDisabled })
        tool.isMenuBarDimmed = false
        #expect(await waitUntil { !button.appearsDisabled })
        // Nothing else was done for it: the same icon all along, and no item listed or drawn again.
        #expect(reloads == 0 && listings == 0)
        #expect(controller.creationLog == created)
        #expect(controller.toolItems["tool.second"]?.statusItem.button === button)
    }

    @Test func aToolThatIsDimmedAlreadyComesUpDimmed() throws {
        tool.isMenuBarDimmed = true
        #expect(try show().button?.appearsDisabled == true)
    }

    @Test func settingsOpensTheToolsOwnPage() throws {
        var pages: [String] = []
        controller.openTool = { pages.append($0) }
        _ = try show(with: [PlainTool()])
        let menu = NSMenu()
        try #require(controller.toolItems["tool.second"]).menuNeedsUpdate(menu)
        try #require(menu.items.last as? ActionMenuItem).run()
        #expect(pages == ["tool.second"])
    }

    @Test func theAppOpensClipboardsPage() {
        let app = AppDelegate()
        app.settingsModel.controller.openTool(app.clipboard.menuBarID)
        #expect(app.settingsModel.destination == .clipboard)
        #expect(SettingsPageAppearance.tool("tool.clipboard").symbolName == app.clipboard.menuBarSymbolName)
    }

    /// The app turns Settings to that page. Copy Text's stands in for that of a tool it doesn't know.
    @Test(arguments: ["tool.copyText", "tool.unknown"])
    func theAppOpensThePageOfATool(menuBarID: String) {
        let model = AppDelegate().settingsModel
        #expect(model.destination != .copyText)
        model.controller.openTool(menuBarID)
        #expect(model.destination == .copyText)
        #expect(SettingsPageAppearance.tool(menuBarID).symbolName == SettingsPageAppearance.copyText.symbolName)
    }
}
