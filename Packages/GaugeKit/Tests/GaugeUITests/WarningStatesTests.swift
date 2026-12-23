import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins the shared memory of which items are past their limit: it holds a warning within the
/// margin, says the same to every copy of an item, and is written only after drawing.
@Suite @MainActor struct WarningStatesTests {
    private let states = WarningStates()
    private let item = MenuBarItem.fixture(
        warningRule: WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true, margin: 0.05))

    private func reading(_ value: Double?, applies: Bool = true) -> MenuBarReading {
        MenuBarReading(
            valueText: value.map { Formatters.percent($0) }, fraction: value, warningValue: value,
            warningApplies: applies)
    }

    @discardableResult
    private func record(_ value: Double?, limit: Double = 0.9) -> Bool? {
        states.record(reading(value), of: item, limit: limit)
    }

    private var isPast: Bool { states.isPast(0.9, itemID: item.id) }

    @Test func holdsWithinTheMarginInBothDirections() {
        #expect(record(0.88) == false)
        #expect(record(0.92) == true)
        #expect(record(0.88) == true)
        #expect(isPast)
        #expect(record(0.84) == false)
        #expect(!isPast)
        // Back up inside the margin: still off.
        #expect(record(0.88) == false)
    }

    @Test func recordingTheSameReadingAgainChangesNothing() {
        record(0.92)
        record(0.88)
        #expect(record(0.88) == true)
        record(0.84)
        #expect(record(0.84) == false)
    }

    /// No value says neither that all is well nor that it isn't.
    @Test func aMissingReadingKeepsWhatWasKnown() {
        #expect(record(nil) == nil)
        #expect(!isPast)
        record(0.92)
        #expect(record(nil) == nil)
        #expect(states.record(reading(.nan), of: item, limit: 0.9) == nil)
        #expect(isPast)
        #expect(record(0.88) == true)
    }

    /// Plugging in ends a battery warning, although there is no value to compare.
    @Test func aRuleThatDoesNotApplyIsNotPastItsLimit() {
        record(0.92)
        #expect(states.record(reading(nil, applies: false), of: item, limit: 0.9) == false)
        #expect(!isPast)
        #expect(record(0.88) == false)
    }

    /// Moving the limit starts afresh: 92% is past 90%, and simply fine under 95%.
    @Test func aMovedLimitStartsAfresh() {
        record(0.92)
        #expect(!states.isPast(0.95, itemID: item.id))
        #expect(record(0.92, limit: 0.95) == false)
        #expect(!isPast)
        #expect(record(0.92, limit: 0.85) == true)
        #expect(record(0.81, limit: 0.85) == true)
    }

    @Test func anItemWithoutARuleIsNeverPast() {
        #expect(states.record(reading(0.99), of: .fixture(), limit: 0) == nil)
        #expect(!states.isPast(0, itemID: "x"))
    }

    @Test func keepOnlyForgetsTheRest() {
        let other = MenuBarItem.fixture(id: "other", warningRule: item.warningRule)
        record(0.92)
        states.record(reading(0.95), of: other, limit: 0.9)
        states.keepOnly(["other"])
        #expect(!isPast)
        #expect(states.isPast(0.9, itemID: "other"))
    }

    // MARK: - Labels

    private let options = MenuBarOptions(style: .value, showValue: true, warningEnabled: true, warningThreshold: 0.9)

    @Test func aLabelStaysRedWithinTheMarginOnlyIfItWasRed() {
        func isRed(_ value: Double?, was: Bool) -> Bool {
            MenuBarLabel(item: item, reading: reading(value), options: options, wasWarning: was).isWarning
        }
        #expect(isRed(0.88, was: true))
        #expect(!isRed(0.88, was: false))
        #expect(!isRed(0.84, was: true))
        #expect(!isRed(nil, was: true))
    }

    /// The live label records each reading and limit it draws, also with the red warning off,
    /// so a copy added later starts out agreeing with it.
    @Test func liveLabelsRecordWhatTheyDraw() {
        let source = ReadingSource(reading(0.92))
        let live = MenuBarItem(
            id: "x", title: "X", caption: "X", symbolName: "cpu", tint: .blue, defaultEnabled: true,
            warningRule: item.warningRule, reading: { source.reading })
        var off = options
        off.warningEnabled = false
        func label(_ options: MenuBarOptions) -> some View {
            LiveMenuBarLabel(item: live, options: options).environment(\.warningStates, states)
        }
        let view = NSHostingView(rootView: label(off))
        view.layoutSubtreeIfNeeded()
        #expect(isPast)

        source.reading = reading(0.88)
        view.rootView = label(off)
        view.layoutSubtreeIfNeeded()
        #expect(isPast)

        var moved = off
        moved.warningThreshold = 0.85
        view.rootView = label(moved)
        view.layoutSubtreeIfNeeded()
        #expect(states.isPast(0.85, itemID: "x"))

        source.reading = reading(0.7)
        view.rootView = label(moved)
        view.layoutSubtreeIfNeeded()
        #expect(!states.isPast(0.85, itemID: "x"))
    }

    /// The menu bar, the Combined item and Settings' previews draw 88% red together after 92%.
    @Test func everyCopyIsRedFromTheSharedMemory() throws {
        let shown = MenuBarItem.fixture(warningRule: item.warningRule, reading: reading(0.88))
        let label = LiveMenuBarLabel(item: shown, options: options)
        let feature = StubFeature()
        let entry = CombinedEntry(templateID: shown.id, style: .value)
        let combined = CombinedMenuBarLabel(entries: [
            CombinedLabelEntry(entry: entry, item: shown, feature: feature, options: options)
        ])
        #expect(try !isRed(label) && !isRed(combined))
        record(0.92)
        #expect(try isRed(label) && isRed(combined))
    }

    /// Whether `view`, drawn with the shared memory, has red ink.
    private func isRed(_ view: some View) throws -> Bool {
        let renderer = ImageRenderer(content: view.environment(\.warningStates, states).fixedSize())
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5
                else { continue }
                if color.redComponent > 0.6, color.greenComponent < 0.4, color.blueComponent < 0.4 { return true }
            }
        }
        return false
    }
}

/// A reading tests change by hand.
@MainActor @Observable
private final class ReadingSource {
    var reading: MenuBarReading
    init(_ reading: MenuBarReading) { self.reading = reading }
}

/// A feature that shows and does nothing.
@MainActor
private final class StubFeature: Feature {
    static let id: FeatureID = "stub"
    static let displayName: LocalizedStringResource = "Stub"
    static let symbolName = "circle"
    let isAvailable = true
    let menuBarItems: [MenuBarItem] = []
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
