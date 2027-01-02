import AppKit
import SwiftUI

/// Takes pictures of real windows, as the window server shows them.
///
/// ``ViewRenderer`` is quicker, but asks views to draw themselves, and some then differ from what
/// is on screen: a search field, and so a shortcut recorder, shows its text twice, and a window's
/// toolbar and materials are missing. An app may take pictures of its own windows without asking.
@MainActor
public enum WindowRenderer {
    /// Where the windows go: on no screen, so nobody sees them.
    private static let origin = CGPoint(x: -6000, y: 200)

    /// Makes windows draw themselves as the active one: with colour in their switches, buttons and
    /// selection. Tests run while another app is in front, and macOS lets no app push past it.
    private static let looksActive: Void = {
        let always: @convention(block) (NSWindow) -> Bool = { _ in true }
        for name in [
            "_hasActiveAppearance", "_hasKeyAppearance", "_hasActiveControls", "hasKeyAppearance", "isKeyWindow",
            "isMainWindow",
        ] {
            guard let method = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(always))
        }
    }()

    /// Keeps windows off the screens, and draws them there all the same.
    private static let staysOutOfSight: Void = {
        // macOS moves one with a title back onto a screen when it is shown.
        let asItIs: @convention(block) (NSWindow, CGRect, NSScreen?) -> CGRect = { _, frame, _ in frame }
        let constrain = #selector(NSWindow.constrainFrameRect(_:to:))
        if let method = class_getInstanceMethod(NSWindow.self, constrain) {
            method_setImplementation(method, imp_implementationWithBlock(asItIs))
        }
        // Off the screens they can't be seen, and what they show would not be kept up to date.
        let inSight: @convention(block) (NSWindow) -> UInt = { _ in NSWindow.OcclusionState.visible.rawValue }
        if let method = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.occlusionState)) {
            method_setImplementation(method, imp_implementationWithBlock(inSight))
        }
    }()

    /// What the window server shows of `window`, which must be on screen (any place will do).
    public static func image(of window: NSWindow) -> NSBitmapImageRep? {
        typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let onlyThisWindow: UInt32 = 1 << 3
        guard let create = function("CGWindowListCreateImage", as: WindowImage.self) else { return nil }
        return create(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow)
            .flatMap { inSRGB($0.takeRetainedValue()) }
    }

    /// `windows`, frontmost first, in one picture, such as a popover over the window it belongs to.
    /// The window server puts them together, so what shines through does so as on screen.
    public static func image(of windows: [NSWindow]) -> NSBitmapImageRep? {
        typealias WindowsImage = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        // The list holds the bare numbers where objects are expected.
        var numbers = windows.map { UnsafeRawPointer(bitPattern: $0.windowNumber) }
        guard let create = function("CGWindowListCreateImageFromArray", as: WindowsImage.self),
            let list = CFArrayCreate(nil, &numbers, numbers.count, nil)
        else { return nil }
        return create(.null, list, 0).flatMap { inSRGB($0.takeRetainedValue()) }
    }

    private static let withoutShadow: UInt32 = 1 << 0

    /// Swift no longer offers the functions that take pictures of windows, though macOS still has
    /// them. Their replacement, ScreenCaptureKit, asks for a permission.
    private static func function<Function>(_ name: String, as type: Function.Type) -> Function? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    /// `image` in the colours every other screen and app shows alike, not in this display's own.
    private static func inSRGB(_ image: CGImage) -> NSBitmapImageRep? {
        let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: size)
        return context.makeImage().map(NSBitmapImageRep.init(cgImage:))
    }

    /// Writes "<name>-light.png" and "<name>-dark.png" of `view` in a window without a title bar
    /// when GAUGE_RENDER_DIR is set.
    public static func write(_ view: some View, named name: String, width: CGFloat) async throws {
        guard ViewRenderer.folder != nil else { return }
        for isDark in [false, true] {
            let host = NSHostingView(
                rootView: view.frame(width: width).background(Color(nsColor: .windowBackgroundColor)))
            let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(host.fittingSize)
            try await write(window, named: name, isDark: isDark)
            window.close()
        }
    }

    private struct InSight: Error {}

    /// Nobody is to see a window of a test.
    private static func requireOutOfSight(_ window: NSWindow) throws {
        let isSeen = NSScreen.screens.contains { $0.frame.intersects(window.frame) }
        let stays = window.constrainFrameRect(window.frame, to: window.screen ?? NSScreen.main) == window.frame
        guard isSeen || !stays else { return }
        window.orderOut(nil)
        throw InSight()
    }

    /// Writes "<name>-light.png" or "<name>-dark.png" of `window`, moved off the screens, when
    /// GAUGE_RENDER_DIR is set. With `isActive` off it isn't made to look like the active one, for a window that never
    /// is; no other may have been drawn before it then.
    public static func write(
        _ window: NSWindow, named name: String, isDark: Bool, isActive: Bool = true
    ) async throws {
        guard ViewRenderer.folder != nil else { return }
        if isActive { looksActive }
        staysOutOfSight
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.setFrameOrigin(origin)
        try requireOutOfSight(window)
        window.orderFrontRegardless()
        try requireOutOfSight(window)
        // Until the first readings are drawn and switches have slid to their places.
        try await Task.sleep(for: .seconds(1))
        try ViewRenderer.save(image(of: window), named: name, isDark: isDark)
    }
}
