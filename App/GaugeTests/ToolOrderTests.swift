import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// Pins the place of a tool's icon among the menu bar's items: in General's list and in the menu bar.
@MainActor
@Suite(.serialized)
final class ToolOrderTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let tool = PlainTool()
    private let controller: StatusBarController
    private let model: SettingsModel

    init() {
        let features: [any Feature] = [OrderItemsFeature(itemIDs: ["cpu", "memory"])]
        let sampler = Sampler()
        controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        controller.tool = tool
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        controller.onItemsChange = { [weak model] in model?.refreshEntries() }
        controller.reload()
    }

    @Test func itsIconIsLastUntilMoved() {
        #expect(model.instances.map(\.id) == ["cpu", "memory", "tool.plain"])
        #expect(controller.displayedItemIDs == ["cpu", "memory", "tool.plain"])
        #expect(controller.toolItem != nil)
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
        #expect(controller.toolItem == nil)
    }

    /// Its switch is on the tool's own page, which knows nothing of the list.
    @Test func theListAndTheMenuBarFollowItsSwitch() async {
        tool.isInMenuBar = false
        #expect(await waitUntil { self.controller.toolItem == nil })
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
        #expect(controller.toolItem == nil)
        #expect(await waitUntil { self.model.instance(id: "tool.plain")?.isShown == false })
        #expect(model.instances.map(\.id) == ["cpu", "tool.plain", "memory"])
        tool.isEnabled = true
        #expect(await waitUntil { self.controller.displayedItemIDs == ["cpu", "tool.plain", "memory"] })
        #expect(controller.toolItem != nil)
    }

    @Test func leavingTheMenuBarTakesItAlong() {
        controller.leaveMenuBar()
        #expect(controller.toolItem == nil)
    }
}
