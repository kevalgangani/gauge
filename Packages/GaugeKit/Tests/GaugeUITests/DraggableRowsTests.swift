import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins rows that are dragged into order: equal ones as Settings has them, and those of a dropdown,
/// which differ in height, have no lines and rest while one of them is open.
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct DraggableRowsTests {
    private let model = OrderModel()

    /// How far below the first row each one starts.
    private func tops(_ rows: some View) async throws -> [CGFloat] {
        let view = HostedView(rows)
        let frames = try await view.elements().map(\.frame)
        let first = try #require(frames.first)
        return frames.map { first.maxY - $0.maxY }
    }

    // MARK: Heights and lines

    @Test func rowsAreAsHighAsTheirContentUnlessTold() async throws {
        #expect(try await tops(OrderHost(model: model)) == [0, 20, 80])
        #expect(try await tops(OrderHost(model: model, rowHeight: 70)) == [0, 70, 140])
    }

    @Test func linesAreAnOption() throws {
        func lines(_ hasLines: Bool) throws -> Int {
            let view = OrderHost(model: model, hasLines: hasLines, isLabelled: false)
            return try #require(ViewRenderer.image(of: view, width: 200, isDark: false)).hairlineRows.count
        }
        #expect(try lines(true) == 2)
        #expect(try lines(false) == 0)
    }

    // MARK: Dragging

    /// Drags the middle of a row by `distance`, down being positive.
    private func drag(_ id: String, by distance: CGFloat, paused: Bool = false) async throws {
        model.isPaused = paused
        try await ActiveApp.pretending {
            let window = Mouse.window(for: OrderHost(model: model))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let content = try #require(window.contentView)
            // On a busy Mac the rows may get their places late, and a drag begins where they are.
            var place = CGRect.zero
            let isPlaced = await waitUntil(each: window.layOut) {
                place = AccessibilityElement(of: content).all.first { $0.label.hasPrefix(id) }?.frame ?? .zero
                return !place.isEmpty
            }
            try #require(isPlaced, "\(id)")
            let frame = window.convertFromScreen(place)
            let start = CGPoint(x: frame.midX, y: frame.midY)
            ActiveApp.keepInFront(window)
            try await Mouse.drag(from: start, to: CGPoint(x: start.x, y: start.y - distance), in: window)
        }
    }

    /// The tall row in the middle is passed at its middle, 30 points down.
    @Test(arguments: [
        (id: "low", distance: 24.0, expected: ["low", "tall", "last"]),
        (id: "low", distance: 36.0, expected: ["tall", "low", "last"]),
        (id: "tall", distance: 14.0, expected: ["low", "last", "tall"]),
        (id: "tall", distance: -14.0, expected: ["tall", "low", "last"]),
        (id: "last", distance: -36.0, expected: ["low", "last", "tall"]),
    ])
    func aRowGoesWhereItIsLetGo(id: String, distance: Double, expected: [String]) async throws {
        try await drag(id, by: distance)
        // There it may also be let go late.
        #expect(await waitUntil { model.ids == expected }, "\(model.ids)")
    }

    /// As one in the paste queue, when the shortcut pastes that very item. Its end never comes, and the next drag
    /// begins as always. The one that comes back has nothing of that drag.
    @Test(arguments: [false, true]) func aRowCanGoWhileItIsDragged(comesBack: Bool) async throws {
        try await ActiveApp.pretending {
            let window = Mouse.window(for: OrderHost(model: model))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let content = try #require(window.contentView)
            var start = try await middle(of: "low", in: window)
            ActiveApp.keepInFront(window)
            var step = 0
            // In one go, as a press that is held here would swallow those of other tests.
            Mouse.dragAtOnce(from: start, to: CGPoint(x: start.x, y: start.y - 24), in: window) { [model] in
                step += 1
                if step == 5 {
                    model.ids.removeFirst()
                    let isTakenOut = Self.runLoop {
                        AccessibilityElement(of: content).all.filter { !$0.label.isEmpty }.count == 2
                    }
                    #expect(isTakenOut)
                }
                // It fades out under the pointer first, where its gesture goes on.
                if step == 8 { #expect(Self.runLoop { model.gone == ["low"] }) }
            }
            #expect(model.ids == ["tall", "last"])
            if comesBack { model.ids = ["low", "tall", "last"] }
            start = try await middle(of: "last", in: window)
            ActiveApp.keepInFront(window)
            try await Mouse.drag(from: start, to: CGPoint(x: start.x, y: start.y + 100), in: window)
            let expected = comesBack ? ["last", "low", "tall"] : ["last", "tall"]
            #expect(await waitUntil { model.ids == expected }, "\(model.ids)")
        }
    }

    /// Lets the window draw until `isDone`, with the mouse button down. Other tests wait meanwhile.
    private static func runLoop(until isDone: () -> Bool) -> Bool {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isDone() {
            guard ContinuousClock.now < deadline else { return false }
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        return true
    }

    /// The middle of the row `id`, once all rows are as the model has them and stand still.
    private func middle(of id: String, in window: NSWindow) async throws -> CGPoint {
        let content = try #require(window.contentView)
        var (places, times): ([CGRect], Int) = ([], 0)
        let isPlaced = await waitUntil(each: window.layOut) {
            let rows = AccessibilityElement(of: content).all.filter { element in
                ["low", "tall", "last"].contains { element.label.hasPrefix($0) }
            }
            let now = rows.sorted { $0.label < $1.label }.map(\.frame)
            times = now == places && rows.count == model.ids.count && !now.contains(where: \.isEmpty) ? times + 1 : 0
            places = now
            return times == 10
        }
        try #require(isPlaced, "\(id)")
        let place = try #require(AccessibilityElement(of: content).all.first { $0.label.hasPrefix(id) }).frame
        let frame = window.convertFromScreen(place)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @Test func whilePausedNothingIsDragged() async throws {
        try await drag("low", by: 60, paused: true)
        #expect(model.ids == ["low", "tall", "last"])
    }

    /// A row that opens pauses the list. Its slider must not be made anew under the pointer.
    @Test func pausingKeepsTheRowsAndTheirState() async throws {
        let view = HostedView(OrderHost(model: model))
        let before = try await view.elements().map(\.label)
        #expect(Set(before).count == 3)
        model.isPaused = true
        #expect(try await view.elements().map(\.label) == before)
        model.isPaused = false
        #expect(try await view.elements().map(\.label) == before)
    }

    // MARK: A switch in a dropdown

    @Test func aSwitchRowIsOneSwitchWithItsName() async throws {
        let view = HostedView(SwitchHost(model: model))
        #expect(try await view.elements().map(\.spoken) == ["Mute every microphone, 0"])
        try #require(try await view.element("Mute every microphone")).press { model.isOn }
        #expect(model.isOn)
        #expect(try await view.elements().map(\.spoken) == ["Mute every microphone, 1"])
    }

    /// The name starts at one edge and the switch ends at the other, like the rows around it.
    @Test func aSwitchRowReachesFromEdgeToEdge() throws {
        model.isOn = true
        let image = try #require(ViewRenderer.image(of: SwitchHost(model: model), width: 292, isDark: false))
        #expect(try #require(image.drawnColumns(in: 0...100, above: 0.3)).lowerBound <= 2)
        #expect(try #require(image.drawnColumns(in: 200...291, above: 0.1)).upperBound >= 288)
    }

    /// In other languages: a second line rather than half a sentence.
    @Test func aLongNameWraps() {
        func height(_ name: String) -> CGFloat {
            let row = SwitchRow(Text(verbatim: name), isOn: .constant(false)).frame(width: 292)
            return NSHostingView(rootView: row).fittingSize.height
        }
        #expect(height(String(repeating: "Every microphone ", count: 5)) > height("Mute") + 8)
    }
}

@MainActor @Observable
private final class OrderModel {
    var ids = ["low", "tall", "last"]
    /// The rows whose views are gone.
    @ObservationIgnored var gone: [String] = []
    var isPaused = false
    var isOn = false
}

private struct OrderHost: View {
    let model: OrderModel
    var rowHeight: CGFloat?
    var hasLines = true
    var isLabelled = true

    var body: some View {
        DraggableRows(ids: model.ids, rowHeight: rowHeight, hasLines: hasLines, isPaused: model.isPaused) { id in
            OrderRow(id: id, isLabelled: isLabelled).onDisappear { model.gone.append(id) }
        }
        .onMoveRow { model.ids = ListOrder.moving($0, to: $1, in: model.ids) }
    }
}

/// A row whose name for VoiceOver holds a number it draws once, when it is made.
private struct OrderRow: View {
    let id: String
    let isLabelled: Bool
    @State private var number = Int.random(in: 0...1_000_000_000)

    var body: some View {
        Color.clear
            .frame(height: id == "tall" ? 60 : 20)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: isLabelled ? "\(id) \(number)" : id))
    }
}

private struct SwitchHost: View {
    @Bindable var model: OrderModel

    var body: some View { SwitchRow(Text(verbatim: "Mute every microphone"), isOn: $model.isOn) }
}
