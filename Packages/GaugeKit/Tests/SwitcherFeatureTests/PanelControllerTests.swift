import AppKit
import Testing

@testable import SwitcherFeature

/// What clicks on the panel do. It is never shown: the clicks are handed to its window.
@MainActor
struct PanelControllerTests {
    private final class Notes { var actions: [PanelAction] = [] }
    private let controller = PanelController(isOnScreen: false)
    private let notes = Notes()

    init() {
        controller.onAction = { [notes] in notes.actions.append($0) }
    }

    private func show(_ layout: SwitcherLayout) -> PanelModel {
        let entries = [
            SwitcherSessionTests.entry(1, app: 1), SwitcherSessionTests.entry(2, app: 1),
            SwitcherSessionTests.entry(3, app: 2),
        ]
        let model = PanelModel(
            session: SwitcherSession(slot: .apps, entries: entries, mark: .window(2)),
            look: PanelLook(layout: layout), pictures: WindowPictures())
        controller.show(model, on: CGRect(x: 0, y: 0, width: 1440, height: 900), ignoresHover: false)
        return model
    }

    /// Presses or lets go of a mouse button at a point of the plan.
    private func send(_ type: NSEvent.EventType, _ point: CGPoint) throws {
        let panel = try #require(controller.panel)
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: point.x, y: panel.frame.height - point.y), modifierFlags: .command,
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
    }

    private func click(_ point: CGPoint) throws {
        try send(.leftMouseDown, point)
        try send(.leftMouseUp, point)
    }

    private func middle(_ frame: CGRect?) throws -> CGPoint {
        let frame = try #require(frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @Test func thePanelNeverTakesTheKeyboard() throws {
        let model = show(.previews)
        let panel = try #require(controller.panel)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel))
        #expect(
            panel.level > .floating && panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(panel.frame.size == model.plan.size && !panel.isVisible)
        let height = CGDisplayBounds(CGMainDisplayID()).height
        #expect(abs(panel.frame.midX - 720) <= 1 && abs(panel.frame.midY - (height - 450)) <= 1)
    }

    @Test func aClickChooses() throws {
        let model = show(.previews)
        try click(middle(model.plan.cards.last?.frame))
        #expect(notes.actions == [.choose(.window(3))])
        // Empty space does nothing, and neither does letting go somewhere else.
        try click(CGPoint(x: 3, y: 3))
        try send(.leftMouseDown, middle(model.plan.cards.first?.frame))
        try send(.leftMouseUp, middle(model.plan.cards.last?.frame))
        #expect(notes.actions.count == 1)
    }

    @Test func theCardUnderThePointerHasACloseButton() throws {
        let model = show(.previews)
        let card = try #require(model.plan.cards.first?.frame)
        let corner = CGPoint(x: card.minX + 10, y: card.minY + 10)
        try click(corner)
        model.hovered = .window(1)
        try click(corner)
        #expect(notes.actions == [.choose(.window(1)), .close(.window(1))])
    }

    @Test func otherButtonsDoNothing() throws {
        let model = show(.previews)
        let point = try middle(model.plan.cards.first?.frame)
        try send(.rightMouseDown, point)
        try send(.rightMouseUp, point)
        #expect(notes.actions.isEmpty)
        controller.panel?.onClick?(.otherMouseDown, 3, point)
        #expect(notes.actions.isEmpty)
        controller.panel?.onClick?(.otherMouseDown, 2, point)
        #expect(notes.actions == [.close(.window(1))])
    }

    @Test func anIconStandsForTheMarkedWindowOrTheLatest() throws {
        let model = show(.icons)
        try click(middle(model.plan.icons.first?.frame))
        try click(middle(model.plan.icons.last?.frame))
        #expect(notes.actions == [.choose(.window(2)), .choose(.window(3))])
        // Beside the narrower of the two parts is already outside the panel.
        #expect(model.plan.pieces[1].minX > 1)
        try click(CGPoint(x: 1, y: model.plan.pieces[1].midY))
        #expect(notes.actions.last == .leave)
    }

    @Test func aToolTipHasTheTitleAsItIsNow() throws {
        let long = String(repeating: "A title that is cut short. ", count: 10)
        let model = show(.previews)
        let content = try #require(controller.panel?.contentView as? SwitcherPanelContent)
        #expect(content.toolTips.isEmpty)
        for title in [long + "1", long + "2"] {
            var session = model.session
            session.update([
                SwitcherSessionTests.entry(1, app: 1, title), SwitcherSessionTests.entry(2, app: 1),
                SwitcherSessionTests.entry(3, app: 2),
            ])
            model.show(session)
            controller.refresh()
            #expect(content.toolTips.map(\.title) == [title])
        }
        #expect(content.toolTips.first?.frame == model.plan.cards.first?.frame)
    }

    @Test func thePanelFollowsTheSession() throws {
        let model = show(.previews)
        let width = try #require(controller.panel?.frame.width)
        var session = model.session
        session.update(Array(session.entries.prefix(1)))
        model.show(session)
        controller.refresh()
        let frame = try #require(controller.panel?.frame)
        #expect(frame.width < width && abs(frame.midX - 720) <= 1)
        controller.hide()
        try click(CGPoint(x: 100, y: 100))
        #expect(notes.actions.isEmpty)
    }
}
