import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// Pins the place of a tool's icon among the menu bar's items: in General's list and in the menu bar.
@MainActor
@Suite(.showsNothing, .serialized)
final class ToolOrderTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let tool = PlainTool()
    private let controller: StatusBarController
    private let model: SettingsModel

    init() {
        let features: [any Feature] = [OrderItemsFeature(itemIDs: ["cpu", "memory"])]
        let sampler = Sampler()
        controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        controller.tools = [tool]
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        controller.onItemsChange = { [weak model] in model?.refreshEntries() }
        controller.reload()
    }

    @Test func itsIconIsLastUntilMoved() {
        #expect(model.instances.map(\.id) == ["cpu", "memory", "tool.plain"])
        #expect(controller.displayedItemIDs == ["cpu", "memory", "tool.plain"])
        #expect(controller.toolItems["tool.plain"] != nil)
    }

    @Test func movedBetweenTwoItemsItIsThereInTheMenuBar() {
        model.moveItem("tool.plain", to: 1)
        #expect(settings.menuBarOrder == ["cpu", "tool.plain", "memory"])
        #expect(controller.displayedItemIDs == ["cpu", "tool.plain", "memory"])
        // Created right to left, as macOS puts each new one to the left.
        #expect(controller.creationLog.suffix(3) == ["memory", "tool.plain", "cpu"])
    }

    @Test func removingItInTheListHidesTheIcon() {
        model.removeInstance("tool.plain")
        #expect(!tool.isInMenuBar)
        #expect(model.instances.map(\.id) == ["cpu", "memory"])
        #expect(controller.displayedItemIDs == ["cpu", "memory"])
        #expect(controller.toolItems.isEmpty)
    }

    /// Its switch is on the tool's own page, which knows nothing of the list.
    @Test func theListAndTheMenuBarFollowItsSwitch() async {
        tool.isInMenuBar = false
        #expect(await waitUntil { self.controller.toolItems.isEmpty })
        #expect(await waitUntil { self.model.instances.map(\.id) == ["cpu", "memory"] })
        tool.isInMenuBar = true
        #expect(await waitUntil { self.controller.displayedItemIDs == ["cpu", "memory", "tool.plain"] })
        #expect(await waitUntil { self.model.instances.count == 3 })
    }

    /// As a module's items do: gone from the menu bar, and still in the list, to come back to their place.
    @Test func turnedOffItsIconGoesAndKeepsItsPlace() async throws {
        model.moveItem("tool.plain", to: 1)
        tool.isEnabled = false
        #expect(await waitUntil { self.controller.displayedItemIDs == ["cpu", "memory"] })
        #expect(controller.toolItems.isEmpty)
        #expect(await waitUntil { self.model.instance(id: "tool.plain")?.isShown == false })
        #expect(model.instances.map(\.id) == ["cpu", "tool.plain", "memory"])
        tool.isEnabled = true
        #expect(await waitUntil { self.controller.displayedItemIDs == ["cpu", "tool.plain", "memory"] })
        #expect(controller.toolItems["tool.plain"] != nil)
    }

    // MARK: Two tools

    /// Shows a second tool after the first, as the app does with all of its tools.
    private func addSecondTool() -> PlainTool {
        let second = PlainTool(menuBarID: "tool.second")
        controller.tools = [tool, second]
        controller.reload()
        model.refreshEntries()
        return second
    }

    @Test func twoToolsKeepTheirPlacesApart() {
        _ = addSecondTool()
        #expect(controller.displayedItemIDs == ["cpu", "memory", "tool.plain", "tool.second"])
        model.moveItem("tool.second", to: 0)
        #expect(controller.displayedItemIDs == ["tool.second", "cpu", "memory", "tool.plain"])
    }

    @Test func aNewToolLeavesASavedOrderAlone() {
        settings.menuBarOrder = ["tool.plain", "cpu", "memory"]
        _ = addSecondTool()
        #expect(controller.displayedItemIDs == ["tool.plain", "cpu", "memory", "tool.second"])
        #expect(settings.menuBarOrder == ["tool.plain", "cpu", "memory"])
    }

    @Test func turningOneOffLeavesTheOther() async {
        let second = addSecondTool()
        #expect(Set(controller.toolItems.keys) == ["tool.plain", "tool.second"])
        tool.isEnabled = false
        #expect(await waitUntil { Array(self.controller.toolItems.keys) == ["tool.second"] })
        // The second one is followed just the same.
        second.isInMenuBar = false
        #expect(await waitUntil { self.controller.toolItems.isEmpty })
    }

    @Test func leavingTheMenuBarTakesThemAlong() {
        _ = addSecondTool()
        controller.leaveMenuBar()
        #expect(controller.toolItems.isEmpty)
    }
}
