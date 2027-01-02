import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins the shared rows of Settings: when a limit can be set, when a slider reports that it was
/// let go, what a list of rows offers to VoiceOver, and that the trash button can be seen. Set
/// GAUGE_RENDER_DIR to also write settings-rows{,-contrast}-{light,dark}.png for a visual check.
@Suite(.showsNothing, .survivesRunLoopStops) @MainActor struct SettingsRowsTests {
    private let model = RowsModel()

    // MARK: - Limits

    @Test(arguments: [false, true], [false, true])
    func theLimitCanBeSetWhileTheWarningOrNotifyMeIsOn(warns: Bool, notifies: Bool) throws {
        model.warns = warns
        model.notifies = notifies
        let (window, root) = AccessibilityElement.host(LimitHost(model: model, rule: Self.rule))
        defer { window.close() }
        let slider = try #require(root.first(.slider, label: "Limit"))
        #expect(slider.isEnabled == (warns || notifies))
    }

    /// One wording for every limit, whether the app or a module shows it.
    @Test func theSwitchSaysOnWhichSideOfTheLimitItTurnsRed() {
        func title(_ rule: WarningRule, _ title: Text? = nil) -> String? {
            let (window, root) = AccessibilityElement.host(
                LimitRow(
                    rule: rule, title: title, isOn: .constant(true), threshold: .constant(0.5),
                    notifies: .constant(false), format: { Formatters.percent($0) }, onThresholdEnd: {}))
            defer { window.close() }
            return root.all.first { $0.text.hasPrefix("Turn red") || $0.text.hasPrefix("Red when") }?.text
        }
        #expect(title(Self.rule) == "Turn red above a limit")
        let below = WarningRule(
            comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true)
        #expect(title(below) == "Turn red below a limit")
        // A rule without a limit has no side; the item says when it turns red, if it can.
        #expect(title(.onOff(defaultEnabled: true)) == "Turn red")
        #expect(title(.onOff(defaultEnabled: true), Text(verbatim: "Red when critical")) == "Red when critical")
    }

    @Test func aRuleWithoutALimitHasNoSlider() {
        let (window, root) = AccessibilityElement.host(LimitHost(model: model, rule: .onOff(defaultEnabled: true)))
        defer { window.close() }
        #expect(root.first(.slider) == nil)
        #expect(root.all.filter { $0.role == NSAccessibility.Role.checkBox.rawValue }.count == 2)
    }

    // MARK: - Slider

    /// The slider keeps its short name, and the line below the title is read after it.
    @Test func aSecondLineExplainsTheSlider() throws {
        let (window, root) = AccessibilityElement.host(
            SliderRow(
                title: Text(verbatim: "Limit"), detail: Text(verbatim: "Past it the item turns red."),
                value: .constant(0.5), in: 0...1, step: 0.05, text: "50%"))
        defer { window.close() }
        #expect(root.first(.slider, label: "Limit") != nil)
        #expect(root.all.map(\.spoken).filter { $0 == "Past it the item turns red." }.count == 1)
        #expect(!root.all.contains { $0.role == NSAccessibility.Role.staticText.rawValue && $0.text == "Limit" })
    }

    /// The arrow keys and VoiceOver change the value without a drag, which has no end to wait for.
    @Test func aChangeWithoutADragIsReportedAtOnce() throws {
        model.threshold = 0.5
        let (window, root) = AccessibilityElement.host(SliderHost(model: model))
        defer { window.close() }
        try #require(root.first(.slider, label: "Limit")).increment()
        #expect(model.threshold > 0.5)
        #expect(model.endCount == 1)
    }

    @Test func aDragIsReportedOnceWhenItEnds() async throws {
        model.threshold = 0.5
        let (window, root) = AccessibilityElement.host(SliderHost(model: model))
        defer { window.close() }
        // Only a window on screen passes the mouse on; nobody has to see it.
        window.alphaValue = 0
        window.orderFrontRegardless()
        let frame = window.convertFromScreen(try #require(root.first(.slider, label: "Limit")).frame)
        try await send(.leftMouseDown, at: CGPoint(x: frame.midX, y: frame.midY), to: window)
        for step in 1...4 {
            let x = frame.midX + CGFloat(step) * 15
            try await send(.leftMouseDragged, at: CGPoint(x: x, y: frame.midY), to: window)
        }
        #expect(model.threshold > 0.5)
        #expect(model.endCount == 0)
        try await send(.leftMouseUp, at: CGPoint(x: frame.midX + 60, y: frame.midY), to: window)
        #expect(model.endCount == 1)
    }

    private func send(_ type: NSEvent.EventType, at point: CGPoint, to window: NSWindow) async throws {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        window.sendEvent(try #require(event))
        try await Task.sleep(for: .milliseconds(50))
    }

    // MARK: - Process options

    @Test func groupingNeedsAListToGroup() throws {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = ProcessListPreferences(prefix: "cpu", defaults: store.defaults)
        let isGroupingEnabled = { (showsCount: Bool) throws -> Bool in
            let (window, root) = AccessibilityElement.host(
                ProcessOptionsRows(preferences, title: .verbatim("Top processes"), showsCount: showsCount))
            defer { window.close() }
            #expect((root.first(.popUpButton, label: "Top processes") != nil) == showsCount)
            return try #require(root.first(.checkBox)).isEnabled
        }
        #expect(try isGroupingEnabled(true))
        preferences.topProcessCount = 0
        #expect(try !isGroupingEnabled(true))
        // A list whose length can't be chosen is always there.
        #expect(try isGroupingEnabled(false))
    }

    // MARK: - Lists

    @Test func aListOffersItsActionsToVoiceOver() throws {
        let (window, root) = AccessibilityElement.host(ListHost(model: model))
        defer { window.close() }
        let row = { (name: String) throws in try #require(root.first(.group, label: name)) }
        #expect(try row("One").actionNames == ["Move Down", "Remove"])
        #expect(try row("Two").actionNames == ["Move Up", "Move Down"])
        #expect(try row("Three").actionNames == ["Move Up", "Remove"])
        // Only the rows that can be removed have the button.
        #expect(root.first(.button, label: "Remove One") != nil)
        #expect(root.first(.button, label: "Remove Two") == nil)

        #expect(try row("One").perform("Move Down"))
        #expect(model.ids == ["two", "one", "three"])
        #expect(try row("Three").perform("Move Up"))
        #expect(model.ids == ["two", "three", "one"])
        #expect(try row("Three").perform("Remove"))
        #expect(model.ids == ["two", "one"])
    }

    @Test func aListThatOnlyReordersOffersNoRemove() throws {
        let list = ReorderableList(
            ids: ["one", "two"], onMove: { _, _ in }, name: { Text(verbatim: $0) }, row: { Text(verbatim: $0) })
        let (window, root) = AccessibilityElement.host(list)
        defer { window.close() }
        #expect(try #require(root.first(.group, label: "one")).actionNames == ["Move Down"])
        #expect(root.first(.button) == nil)
    }

    /// Combined's modules that are switched off have no place to move from.
    @Test func aRowThatCannotBeMovedOffersNothing() throws {
        let list = ReorderableList(
            ids: ["one", "two", "three"], onMove: { _, _ in }, canMove: { $0 != "three" },
            name: { Text(verbatim: $0) }, row: { Text(verbatim: $0) })
        let (window, root) = AccessibilityElement.host(list)
        defer { window.close() }
        let actions = { (name: String) throws in try #require(root.first(.group, label: name)).actionNames }
        #expect(try actions("one") == ["Move Down"])
        // Not past the end of those that can.
        #expect(try actions("two") == ["Move Up"])
        #expect(try actions("three").isEmpty)
    }

    @Test func aRowIsSelectedByPressingIt() throws {
        let (window, root) = AccessibilityElement.host(SelectingListHost(model: model))
        defer { window.close() }
        let selected = {
            root.all.filter { $0.role == NSAccessibility.Role.group.rawValue && $0.isSelected }.map(\.label)
        }
        #expect(selected() == ["One"])
        try #require(root.first(.group, label: "Two")).press()
        #expect(model.selectedID == "two")
        #expect(selected() == ["Two"])
    }

    /// A list without a selection must not say it can be pressed.
    @Test func aListWithoutASelectionHasNoPressAction() throws {
        let (window, root) = AccessibilityElement.host(ListHost(model: model))
        defer { window.close() }
        #expect(try !#require(root.first(.group, label: "One")).canBePressed)
        let (other, selecting) = AccessibilityElement.host(SelectingListHost(model: model))
        defer { other.close() }
        #expect(try #require(selecting.first(.group, label: "One")).canBePressed)
    }

    @Test func aListChangesAtOnceWithReduceMotion() {
        #expect(Animation.listChange(reduceMotion: true) == nil)
        #expect(Animation.listChange(reduceMotion: false) != nil)
    }

    // MARK: - Trash button

    /// The symbol's strokes are about a point wide and never reach their full colour, so in dark,
    /// where macOS's fill is faint too, more than the usual 3:1 is asked for.
    @Test(arguments: [ColorScheme.light, .dark], [ColorSchemeContrast.standard, .increased])
    func theTrashStandsOutFromItsButton(scheme: ColorScheme, contrast: ColorSchemeContrast) throws {
        for isActive in [true, false] {
            let button = RemoveButton(Text(verbatim: "One")) {}
                .environment(\._colorSchemeContrast, contrast)
                .environment(\.controlActiveState, isActive ? .key : .inactive)
            let image = try #require(SymbolContrast.image(of: button, isDark: scheme == .dark))
            #expect(SymbolContrast.ratio(in: image) >= (scheme == .dark ? 4.5 : 3))
        }
    }

    // MARK: - Pictures

    @Test func rendersEveryRow() throws {
        let view = SettingsRowsSample()
        let image = try #require(ViewRenderer.image(of: view, width: 648, isDark: false))
        #expect(image.size.height > 400)
        try ViewRenderer.write(view, named: "settings-rows", width: 648)
        try ViewRenderer.write(
            view.environment(\._colorSchemeContrast, .increased), named: "settings-rows-contrast", width: 648)
    }

    private static let rule = WarningRule(
        comparison: .above, range: 0.1...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true)
}

@MainActor @Observable
private final class RowsModel {
    var warns = false
    var notifies = false
    var threshold = 0.9
    var endCount = 0
    var ids = ["one", "two", "three"]
    var selectedID = "one"
}

private struct LimitHost: View {
    @Bindable var model: RowsModel
    let rule: WarningRule

    var body: some View {
        LimitRow(
            rule: rule, isOn: $model.warns,
            threshold: $model.threshold, notifies: $model.notifies, format: { Formatters.percent($0) },
            onThresholdEnd: { model.endCount += 1 })
    }
}

private struct SliderHost: View {
    @Bindable var model: RowsModel

    var body: some View {
        SliderRow(
            title: Text(verbatim: "Limit"), value: $model.threshold, in: 0...1, step: 0.05,
            text: Formatters.percent(model.threshold), onEnd: { model.endCount += 1 })
    }
}

private struct ListHost: View {
    @Bindable var model: RowsModel

    var body: some View {
        ReorderableList(
            ids: model.ids,
            onMove: { model.ids = ListOrder.moving($0, to: $1, in: model.ids) },
            onRemove: { id in model.ids.removeAll { $0 == id } },
            canRemove: { $0 != "two" },
            name: { Text(verbatim: $0.capitalized) },
            row: { Text(verbatim: $0.capitalized) })
    }
}

private struct SelectingListHost: View {
    @Bindable var model: RowsModel

    var body: some View {
        ReorderableList(
            ids: model.ids, onMove: { _, _ in }, onRemove: { id in model.ids.removeAll { $0 == id } },
            name: { Text(verbatim: $0.capitalized) }, row: { Text(verbatim: $0.capitalized) }
        )
        .onSelect(selected: model.selectedID) { model.selectedID = $0 }
    }
}
