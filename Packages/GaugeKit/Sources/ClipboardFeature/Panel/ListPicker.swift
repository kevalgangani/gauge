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
        show(in: view, context)
        // Not while a dialog is open. SwiftUI doesn't tell the controls in a view.
        if view.control.isEnabled != context.environment.isEnabled {
            view.control.isEnabled = context.environment.isEnabled
        }
    }

    private func show(in view: ListScroller, _ context: Context) {
        view.show(items, chosen, isMirrored: context.environment.layoutDirection == .rightToLeft)
    }

    /// As wide as all names need, or as there is room for.
    ///
    /// SwiftUI can ask before it updates the view, and doesn't always ask again after that: the lists of before would
    /// be measured, and all names would share their room.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ListScroller, context: Context) -> CGSize? {
        show(in: nsView, context)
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
    /// Where the chosen one was when this last went there. Until that changes, it stays where the user scrolled.
    private var shown: Place?

    /// Where a name lies, counted from the first one.
    private struct Place: Equatable {
        let filter: ClipFilter?
        let start, width, room: CGFloat
        let isMirrored: Bool
    }

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        row.addSubview(control)
        documentView = row
        wantsLayer = true
        // However it is scrolled.
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateFade), name: NSView.boundsDidChangeNotification, object: self)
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
        let index = items.firstIndex { $0.filter == chosen } ?? -1
        // A click changes the control before anything else knows of it.
        guard
            items != self.items || chosen != self.chosen || direction != control.userInterfaceLayoutDirection
                || index != control.selectedSegment
        else { return }
        let hasOtherItems = items != self.items
        (self.items, self.chosen) = (items, chosen)
        control.userInterfaceLayoutDirection = direction
        if hasOtherItems { control.segmentCount = items.count }
        for (index, item) in items.enumerated() {
            if hasOtherItems { name(index, item) }
            control.setImage(item.color.map { Self.dot($0, isChosen: item.filter == chosen) }, forSegment: index)
        }
        control.selectedSegment = index
        if hasOtherItems { invalidateIntrinsicContentSize() }
        needsLayout = true
        // What is asked for during a layout can get lost.
        if bounds.width > 0 { arrange() }
    }

    private func name(_ index: Int, _ item: ListPicker.Item) {
        let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        // Its start is wider than that already. All of it can take long, as with many flags.
        let start = String(item.name.prefix(200))
        let width = (start as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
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

    private var isMirrored: Bool { control.userInterfaceLayoutDirection == .rightToLeft }

    override func layout() {
        super.layout()
        arrange()
    }

    private func arrange() {
        let (size, hidden) = (fullSize, row.frame.maxX - bounds.maxX)
        row.frame = CGRect(x: 0, y: 0, width: max(size.width, bounds.width), height: size.height)
        control.frame = row.bounds.insetBy(dx: Self.edge.width, dy: Self.edge.height)
        // From right to left the first name is at the far end, which moved if there are more now.
        if isMirrored, shown != nil { move(to: row.frame.maxX - hidden - bounds.width) }
        let place = chosenPlace
        if place != shown {
            shown = place
            showChosen()
        }
        updateFade()
    }

    /// Without the little that the control adds between names, which changes with their number.
    private var chosenPlace: Place {
        let index = control.selectedSegment
        return Place(
            filter: chosen, start: (0..<max(0, index)).reduce(0) { $0 + control.width(forSegment: $1) },
            width: index < 0 ? 0 : control.width(forSegment: index), room: bounds.width, isMirrored: isMirrored)
    }

    /// The segment of the chosen one, here.
    var chosenFrame: CGRect {
        let (place, all) = (chosenPlace, items.indices.reduce(0) { $0 + control.width(forSegment: $1) })
        guard all > 0 else { return .zero }
        let scale = control.bounds.width / all
        let (start, width) = (place.start * scale, place.width * scale)
        let segment = CGRect(
            x: isMirrored ? control.bounds.width - start - width : start, y: 0, width: width,
            height: control.bounds.height)
        return convert(segment, from: control)
    }

    private func showChosen() {
        guard control.selectedSegment >= 0 else { return }
        let segment = chosenFrame
        // With a part of its neighbors, which tells that there are more.
        let more = min(Self.fade + 20, max(0, (bounds.width - segment.width) / 2))
        if segment.minX - more < bounds.minX {
            move(to: segment.minX - more)
        } else if segment.maxX + more > bounds.maxX {
            move(to: segment.maxX + more - bounds.width)
        }
    }

    private func move(to place: CGFloat) {
        scroll(to: constrainBoundsRect(CGRect(origin: CGPoint(x: place, y: 0), size: bounds.size)).origin)
    }

    /// Also for the wheel of a mouse, which only turns up and down.
    override func scrollWheel(with event: NSEvent) {
        guard row.frame.width > bounds.width else { return super.scrollWheel(with: event) }
        let (across, down) = (event.scrollingDeltaX, event.scrollingDeltaY)
        let distance = (abs(across) >= abs(down) ? across : down) * (event.hasPreciseScrollingDeltas ? 1 : 10)
        move(to: bounds.minX - distance)
    }

    // MARK: The ends

    /// Over how much an end that hides something fades out.
    static let fade: CGFloat = 28

    /// The ends that hide something.
    var fadingEnds: Set<CGRectEdge> {
        var ends: Set<CGRectEdge> = []
        // What lies in the edge around the control is no name.
        if bounds.minX - row.frame.minX > Self.edge.width { ends.insert(.minXEdge) }
        if row.frame.maxX - bounds.maxX > Self.edge.width { ends.insert(.maxXEdge) }
        return ends
    }

    /// Cut straight off, a name would look broken. At an end that hides nothing the glass is whole.
    @objc private func updateFade() {
        let ends = fadingEnds
        guard !ends.isEmpty, bounds.width > 2 * Self.fade else {
            if layer?.mask != nil { layer?.mask = nil }
            return
        }
        let mask = layer?.mask as? CAGradientLayer ?? CAGradientLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let (clear, full, part) = (CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), Self.fade / bounds.width)
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [ends.contains(.minXEdge) ? clear : full, full, full, ends.contains(.maxXEdge) ? clear : full]
        mask.locations = [0, part as NSNumber, (1 - part) as NSNumber, 1]
        mask.frame = bounds
        if layer?.mask !== mask { layer?.mask = mask }
    }
}

/// Keeps the keyboard in the search field when it is clicked. With Tab it can still be reached.
private final class ListControl: NSSegmentedControl {
    override var acceptsFirstResponder: Bool { super.acceptsFirstResponder && !isClickedInPanel }

    /// An arrow chooses at once, as in a tab view. macOS would only go to the next name, and Space would choose it.
    override func keyDown(with event: NSEvent) {
        // A control can keep the focus when it is turned off.
        guard isEnabled else { return }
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
