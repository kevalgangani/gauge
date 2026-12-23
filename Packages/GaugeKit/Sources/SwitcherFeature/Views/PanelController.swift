import AppKit
import SwiftUI

/// Shows the panel, keeps it in step with the session, and reads what the pointer does on it.
@MainActor
final class PanelController {
    enum Action: Equatable {
        case mark(EntryID)
        case choose(EntryID)
        case close(EntryID)
        /// A click on anything but the panel, which that gets too.
        case leave
    }

    /// Called with what the user did with the pointer or VoiceOver.
    var onAction: ((Action) -> Void)?

    private(set) var model: PanelModel?
    private var panel: SwitcherPanel?
    private var content: SwitcherPanelContent?
    private var host: NSView?
    private var monitors: [Any] = []
    private var ignoresHover = false
    /// Where the pointer was when the panel opened, until it has moved.
    private var restingPoint: CGPoint?
    /// What was pressed; a click counts when it is let go of on the same.
    private var pressed: PanelPlan.Hit?
    private var toolTips: [EntryID: CGRect] = [:]

    /// How far the pointer has to move to mean it. A nudge of the table moves it a point or two.
    static let restingRadius: CGFloat = 3

    // MARK: - Showing and hiding

    /// Shows `model` in the middle of the display with `frame`.
    func show(_ model: PanelModel, on frame: CGRect, ignoresHover: Bool) {
        hide()
        self.model = model
        self.ignoresHover = ignoresHover
        let panel = panel ?? makePanel()
        self.panel = panel
        display = frame
        let host = NSHostingView(
            rootView: SwitcherPanelView(model: model) { [weak self] in self?.onAction?(.choose($0)) })
        // The plan alone decides the size.
        host.sizingOptions = []
        content?.addSubview(host)
        self.host = host
        restingPoint = NSEvent.mouseLocation
        layOut()
        panel.orderFrontRegardless()
        monitorClicksElsewhere()
    }

    private var display = CGRect.zero

    private func makePanel() -> SwitcherPanel {
        let panel = SwitcherPanel()
        panel.onClick = { [weak self] in self?.clicked($0, button: $1, at: $2) }
        let content = SwitcherPanelContent()
        content.onMove = { [weak self] in self?.pointerMoved() }
        panel.contentView = content
        self.content = content
        return panel
    }

    func hide() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        panel?.orderOut(nil)
        host?.removeFromSuperview()
        host = nil
        content?.setToolTips([])
        toolTips = [:]
        model = nil
        pressed = nil
    }

    /// Shows `session` as it is now.
    func update(_ session: SwitcherSession) {
        guard let model, session != model.session else { return }
        model.show(session)
        layOut()
        updateHovered()
    }

    private func layOut() {
        guard let model, let panel else { return }
        let size = model.plan.size
        let origin = CGPoint(
            x: (display.midX - size.width / 2).rounded(), y: (display.midY - size.height / 2).rounded())
        let frame = CGRect(origin: origin, size: size)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        host?.frame = CGRect(origin: .zero, size: size)
        host?.layoutSubtreeIfNeeded()
        // The shadow follows the shape, which it only looks at when told to.
        panel.invalidateShadow()
        updateToolTips(model)
    }

    /// Lets a title that is cut short be read in full by pointing at its card.
    private func updateToolTips(_ model: PanelModel) {
        let cards = model.plan.cards.filter { card in
            guard let entry = model.session.entry(card.id), !model.look.isMinimal || model.look.layout != .previews
            else { return true }
            let room: CGFloat =
                switch model.look.layout {
                case .previews: GridCard.titleWidth(entry, cardWidth: card.frame.width)
                case .icons, .simple:
                    card.frame.width - 2 * PanelMetrics.inset
                        - CGFloat(EntryState.marks(of: entry).count) * PanelText.mark
                }
            return PanelText.width(entry.title, PanelText.title) > room
        }
        let area = model.plan.cardArea
        let frames = Dictionary(cards.map { ($0.id, $0.frame.intersection(area)) }) { first, _ in first }
            .filter { !$0.value.isEmpty }
        // Set again only when they changed: that takes away one being shown.
        guard frames != toolTips else { return }
        toolTips = frames
        content?.setToolTips(
            frames.compactMap { id, frame in model.session.entry(id).map { (title: $0.title, frame: frame) } })
    }

    // MARK: - The pointer

    /// Where the pointer is in the plan's coordinates.
    private var pointer: CGPoint {
        guard let frame = panel?.frame else { return .zero }
        let point = NSEvent.mouseLocation
        return CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    private func pointerMoved() {
        if let resting = restingPoint {
            let point = NSEvent.mouseLocation
            guard hypot(point.x - resting.x, point.y - resting.y) > Self.restingRadius else { return }
            restingPoint = nil
        }
        updateHovered()
        guard !ignoresHover, let model, let target = target(of: model.plan.hit(at: pointer)),
            target != model.session.mark
        else { return }
        onAction?(.mark(target))
    }

    private func updateHovered() {
        guard let model, restingPoint == nil else { return }
        let hovered: EntryID? = if case .entry(let id) = model.plan.hit(at: pointer) { id } else { nil }
        if model.hovered != hovered { model.hovered = hovered }
    }

    /// The entry something under the pointer stands for.
    private func target(of hit: PanelPlan.Hit?) -> EntryID? {
        switch hit {
        case .entry(let id), .closeButton(let id): id
        case .app(let pid): model?.entry(for: pid)?.id
        case .nothing, .outside, nil: nil
        }
    }

    private func clicked(_ type: NSEvent.EventType, button: Int, at point: CGPoint) {
        guard let model else { return }
        let hit = model.plan.hit(at: point, withCloseButton: model.closeable)
        switch type {
        case .leftMouseDown: pressed = hit
        case .leftMouseUp:
            defer { pressed = nil }
            guard hit == pressed, let target = target(of: hit) else { return }
            if case .closeButton = hit { onAction?(.close(target)) } else { onAction?(.choose(target)) }
        // The middle button; any other does nothing.
        case .otherMouseDown where button == 2:
            if let target = target(of: hit) { onAction?(.close(target)) }
        default: break
        }
    }

    /// Clicks on other apps, and on Gauge's other windows. They do what they always do.
    private func monitorClicksElsewhere() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let others = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.onAction?(.leave) }
        }
        let own = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel { self.onAction?(.leave) }
            }
            return event
        }
        monitors = [others, own].compactMap(\.self)
    }
}
