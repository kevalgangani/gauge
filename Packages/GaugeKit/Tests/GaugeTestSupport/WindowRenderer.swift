import AppKit
import SwiftUI

/// Takes pictures of real windows, as the window server shows them.
///
/// ``ViewRenderer`` is quicker, but asks views to draw themselves, and some then differ from what
/// is on screen: a search field, and so a shortcut recorder, shows its text twice, and a window's
/// toolbar and materials are missing. An app may take pictures of its own windows without asking.
@MainActor
public enum WindowRenderer {
    private struct NoImage: Error {
        let name: String
    }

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

    /// What the window server shows of `window`, which must be on screen (any place will do).
    public static func image(of window: NSWindow) -> NSBitmapImageRep? {
        // Swift no longer offers this function, though macOS still has it. Its replacement,
        // ScreenCaptureKit, asks for a permission.
        typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let onlyThisWindow: UInt32 = 1 << 3
        let withoutShadow: UInt32 = 1 << 0
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: WindowImage.self)
        return create(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow)
            .map { NSBitmapImageRep(cgImage: $0.takeRetainedValue()) }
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

    /// Writes "<name>-light.png" or "<name>-dark.png" of `window`, moved off the screens, when
    /// GAUGE_RENDER_DIR is set.
    public static func write(_ window: NSWindow, named name: String, isDark: Bool) async throws {
        guard let folder = ViewRenderer.folder else { return }
        looksActive
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
        // Until the first readings are drawn and switches have slid to their places.
        try await Task.sleep(for: .seconds(1))
        let file = "\(name)-\(isDark ? "dark" : "light").png"
        guard let data = image(of: window)?.representation(using: .png, properties: [:]) else {
            throw NoImage(name: file)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: file))
    }
}
