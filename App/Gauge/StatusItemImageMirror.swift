import AppKit
import Combine
import SwiftUI

/// Draws a status item's SwiftUI label as its button's image.
///
/// macOS dims a status button's own image in the menu bar of a display that isn't active,
/// as it does for every other app's icons, but not views laid over the button. So the
/// label is rendered to an image whenever it changes, in the menu bar's light or dark
/// appearance, and that image is what the menu bar shows.
@MainActor
final class StatusItemImageMirror {
    private weak var button: NSStatusBarButton?
    private var label: AnyView
    private let renderer = ImageRenderer(content: AnyView(EmptyView()))
    private var changes: AnyCancellable?
    private var appearanceObservation: NSKeyValueObservation?
    private var isRenderScheduled = false
    private var isAppearanceCheckScheduled = false
    private var isDark: Bool?
    /// The pixels of the button's image.
    private var shown: (pixels: Data, scale: CGFloat)?

    init(label: AnyView, button: NSStatusBarButton) {
        self.label = label
        self.button = button
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        changes = renderer.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRender() }
        }
        appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.scheduleAppearanceCheck() }
        }
        updateContent()
    }

    /// Shows `label` from now on.
    func setLabel(_ label: AnyView) {
        self.label = label
        updateContent()
    }

    /// Stops drawing and clears the button's image.
    func stop() {
        changes = nil
        appearanceObservation = nil
        button?.image = nil
    }

    /// Looks at the appearance after the current change has settled, not during it.
    ///
    /// To draw the item for another display's menu bar, macOS switches the button's
    /// appearance and switches it back in one go, each time the image is set. Drawing a
    /// new image for that would start the next such redraw, without end.
    private func scheduleAppearanceCheck() {
        guard !isAppearanceCheckScheduled else { return }
        isAppearanceCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.checkAppearance() }
        }
    }

    private func checkAppearance() {
        isAppearanceCheckScheduled = false
        guard let button, Self.isDark(button) != isDark else { return }
        updateContent()
    }

    private static func isDark(_ button: NSStatusBarButton) -> Bool {
        button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func updateContent() {
        guard let button else { return }
        let isDark = Self.isDark(button)
        self.isDark = isDark
        renderer.content = AnyView(label.environment(\.colorScheme, isDark ? .dark : .light))
        renderer.proposedSize = ProposedViewSize(width: nil, height: NSStatusBar.system.thickness)
        scheduleRender()
    }

    /// Renders once after the current change, as `objectWillChange` fires before it.
    private func scheduleRender() {
        guard !isRenderScheduled else { return }
        isRenderScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.render() }
        }
    }

    private func render() {
        isRenderScheduled = false
        guard let button else { return }
        let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let image = drawImage(scale: scale) else { return }
        // A label is also drawn when a reading changed but not what it shows of it. Each new image has
        // macOS draw the item again for every other display.
        let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.dataProvider?.data as Data?
        if let pixels, let shown, shown == (pixels, scale), button.image?.size == image.size { return }
        shown = pixels.map { ($0, scale) }
        image.isTemplate = false
        button.image = image
    }

    /// The label as an image, drawn on the CPU.
    ///
    /// `ImageRenderer.nsImage` gives the same picture but draws it on the GPU, which keeps
    /// about 200 MB of graphics memory for as long as the label keeps changing.
    func drawImage(scale: CGFloat) -> NSImage? {
        // The label is laid out for this scale; `rasterizationScale` alone leaves it at 1x,
        // rounded to whole points on a Retina display.
        renderer.scale = scale
        var image: NSImage?
        renderer.render(rasterizationScale: scale) { size, draw in
            guard size.width > 0, size.height > 0, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: nil, width: Int((size.width * scale).rounded(.up)),
                    height: Int((size.height * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                    space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            context.scaleBy(x: scale, y: scale)
            draw(context)
            image = context.makeImage().map { NSImage(cgImage: $0, size: size) }
        }
        return image
    }
}

/// Hosts a SwiftUI label inside a status item button without swallowing its clicks.
///
/// The view itself is transparent: it keeps the item's width and VoiceOver value up to date,
/// and ``StatusItemImageMirror`` draws the same label as the button's image, which macOS
/// dims in the menu bar of a display that isn't active.
final class StatusItemHostingView: NSHostingView<AnyView> {
    private var mirror: StatusItemImageMirror?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Adds the view to `button`, filling it, and draws the label as the button's image.
    func show(in button: NSStatusBarButton) {
        frame = button.bounds
        autoresizingMask = [.width, .height]
        alphaValue = 0
        // macOS switches the button's appearance and back to draw it for another display. The view, of
        // which nothing is seen, would be laid out again for both, which took half of Gauge's processor time.
        appearance = NSAppearance(named: .aqua)
        button.addSubview(self)
        mirror = StatusItemImageMirror(label: rootView, button: button)
    }

    /// Replaces the label, in the view and in the button's image.
    func setLabel(_ label: AnyView) {
        rootView = label
        mirror?.setLabel(label)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview == nil {
            mirror?.stop()
            mirror = nil
        }
    }
}
