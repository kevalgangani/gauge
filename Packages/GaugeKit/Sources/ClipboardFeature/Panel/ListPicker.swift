import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Chooses the list that is shown: macOS's own segmented control, as the tabs in a toolbar are.
///
/// SwiftUI's `Picker` shows no colored dot beside a name, cuts no long ones, and can't scroll to the chosen one.
struct ListPicker: NSViewRepresentable {
    /// One of the lists. Only a collection has a color.
    struct Item: Equatable {
        let filter: ClipFilter
        let name: String
        var color: CollectionColor?
    }

    let items: [Item]
    let chosen: ClipFilter
    let choose: (ClipFilter) -> Void

    func makeNSView(context: Context) -> ListScroller { ListScroller() }

    func updateNSView(_ view: ListScroller, context: Context) {
        view.choose = choose
        view.show(items, chosen, isMirrored: context.environment.layoutDirection == .rightToLeft)
    }

    /// As wide as all names need, or as there is room for.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ListScroller, context: Context) -> CGSize? {
        let size = nsView.fullSize
        return CGSize(width: min(size.width, max(proposal.width ?? size.width, 0)), height: size.height)
    }
}

/// The part of the segmented control that there is room for.
///
/// It is the clip view alone, without a scroll view around it: in a scroll view macOS 27 takes the control for
/// content, and gives it a gray ground in place of the glass.
final class ListScroller: NSClipView {
    /// The longest a name gets. A longer one is cut.
    private static let longestName: CGFloat = 180
    /// Around the name and the dot of a segment, both sides together.
    private static let margins: CGFloat = 24

    /// Around the control, for the edge of its glass and its focus ring, which would be cut off here.
    static let edge = CGSize(width: 2, height: 4)

    let control: NSSegmentedControl = ListControl()
    /// What is scrolled: the control with the edge around it.
    private let row = NSView()
    var choose: (ClipFilter) -> Void = { _ in }

    private var items: [ListPicker.Item] = []
    private var chosen: ClipFilter?
    /// How wide it was when it last went to the chosen one; nil when it is to go there again. Otherwise the user may
    /// have scrolled elsewhere.
    private var shownWidth: CGFloat?

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        row.addSubview(control)
        documentView = row
        wantsLayer = true
        control.trackingMode = .selectOne
        control.target = self
        control.action = #selector(chose)
        let name = String(localized: "Lists", bundle: .module)
        control.setAccessibilityLabel(name)
        control.cell?.setAccessibilityLabel(name)
        if #available(macOS 26, *) {
            control.controlSize = .extraLarge
            control.borderShape = .capsule
        } else {
            control.controlSize = .large
        }
        // Gray for the chosen one, as in toolbars. Before macOS 27 it has the accent color.
        if #available(macOS 27, *) { control.role = .tabs }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// What all names need, with the edge.
    var fullSize: CGSize {
        let size = control.intrinsicContentSize
        return CGSize(width: size.width + 2 * Self.edge.width, height: size.height + 2 * Self.edge.height)
    }

    @objc private func chose() {
        guard items.indices.contains(control.selectedSegment) else { return }
        choose(items[control.selectedSegment].filter)
    }

    /// Shows `items` with the one of `chosen` marked and in sight.
    func show(_ items: [ListPicker.Item], _ chosen: ClipFilter, isMirrored: Bool) {
        let direction: NSUserInterfaceLayoutDirection = isMirrored ? .rightToLeft : .leftToRight
        guard items != self.items || chosen != self.chosen || direction != control.userInterfaceLayoutDirection
        else { return }
        let hasOtherItems = items != self.items
        (self.items, self.chosen) = (items, chosen)
        control.userInterfaceLayoutDirection = direction
        if hasOtherItems { control.segmentCount = items.count }
        for (index, item) in items.enumerated() {
            if hasOtherItems { name(index, item) }
            control.setImage(item.color.map { Self.dot($0, isChosen: item.filter == chosen) }, forSegment: index)
        }
        control.selectedSegment = items.firstIndex { $0.filter == chosen } ?? -1
        if hasOtherItems { invalidateIntrinsicContentSize() }
        shownWidth = nil
        needsLayout = true
    }

    private func name(_ index: Int, _ item: ListPicker.Item) {
        let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let width = (item.name as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        control.setLabel(item.name, forSegment: index)
        // Given, and not left to the control: so it stays the same whichever is chosen.
        control.setWidth(
            min(width, Self.longestName) + Self.margins + (item.color == nil ? 0 : Self.dotSize), forSegment: index)
        control.setToolTip(width > Self.longestName ? item.name : nil, forSegment: index)
    }

    // MARK: The dot

    /// With the room around it, which is the same on both sides as the name can be on either.
    private static let dotSize: CGFloat = 15

    /// The color of a collection. It has a ring when it is chosen, to stand out from the color behind it.
    private static func dot(_ color: CollectionColor, isChosen: Bool) -> NSImage {
        NSImage(size: NSSize(width: dotSize, height: dotSize), flipped: false) { frame in
            let circle = NSBezierPath(ovalIn: frame.insetBy(dx: 3, dy: 3))
            color.native.setFill()
            circle.fill()
            if isChosen {
                if #available(macOS 27, *) {
                    NSColor.labelColor.setStroke()
                } else {
                    NSColor.alternateSelectedControlTextColor.setStroke()
                }
                circle.lineWidth = 1.5
                circle.stroke()
            }
            return true
        }
    }

    // MARK: Scrolling

    override func layout() {
        super.layout()
        let size = fullSize
        row.frame = CGRect(x: 0, y: 0, width: max(size.width, bounds.width), height: size.height)
        control.frame = row.bounds.insetBy(dx: Self.edge.width, dy: Self.edge.height)
        // Round where names are cut off, as the control is at its ends.
        layer?.cornerRadius = size.height / 2
        guard shownWidth != bounds.width else { return }
        shownWidth = bounds.width
        showChosen()
    }

    private func showChosen() {
        guard control.selectedSegment >= 0 else { return }
        let widths = items.indices.map { control.width(forSegment: $0) }
        let all = widths.reduce(0, +)
        guard all > 0 else { return }
        // The control has a little more between and around the segments.
        let scale = control.bounds.width / all
        let start = widths[..<control.selectedSegment].reduce(0, +) * scale
        let width = widths[control.selectedSegment] * scale
        let isMirrored = control.userInterfaceLayoutDirection == .rightToLeft
        let segment = CGRect(
            x: isMirrored ? control.bounds.width - start - width : start, y: 0, width: width,
            height: control.bounds.height)
        // With a part of its neighbors, which tells that there are more.
        control.scrollToVisible(segment.insetBy(dx: -min(24, max(0, (bounds.width - width) / 2)), dy: 0))
    }

    /// Also for the wheel of a mouse, which only turns up and down.
    override func scrollWheel(with event: NSEvent) {
        guard row.frame.width > bounds.width else { return super.scrollWheel(with: event) }
        let (across, down) = (event.scrollingDeltaX, event.scrollingDeltaY)
        let distance = (abs(across) >= abs(down) ? across : down) * (event.hasPreciseScrollingDeltas ? 1 : 10)
        scroll(to: constrainBoundsRect(bounds.offsetBy(dx: -distance, dy: 0)).origin)
    }
}

/// Keeps the keyboard in the search field when it is clicked. With Tab it can still be reached.
private final class ListControl: NSSegmentedControl {
    override var acceptsFirstResponder: Bool {
        let isClick = NSApplication.shared.currentEvent.map { [.leftMouseDown, .leftMouseUp].contains($0.type) }
        return isClick != true && super.acceptsFirstResponder
    }

    /// An arrow chooses at once, as in a tab view. macOS would only go to the next name, and Space would choose it.
    override func keyDown(with event: NSEvent) {
        let isMirrored = userInterfaceLayoutDirection == .rightToLeft
        switch Int(event.keyCode) {
        case kVK_LeftArrow: choose(selectedSegment + (isMirrored ? 1 : -1))
        case kVK_RightArrow: choose(selectedSegment + (isMirrored ? -1 : 1))
        case kVK_Space: break
        default: super.keyDown(with: event)
        }
    }

    private func choose(_ segment: Int) {
        guard (0..<segmentCount).contains(segment) else { return }
        selectedSegment = segment
        sendAction(action, to: target)
    }
}
