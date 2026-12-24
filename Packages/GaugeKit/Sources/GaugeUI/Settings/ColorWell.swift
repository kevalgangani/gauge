import AppKit
import GaugeCore
import SwiftUI

/// A colour the user can change: a click opens macOS's popover of swatches beside it, where "Show
/// Colors…" opens the Colours window. SwiftUI's `ColorPicker` opens that window at once.
///
/// The popover's crossed-out swatch and the menu of a right-click go back to the standard colour.
/// Colours have no opacity.
public struct ColorWell: View {
    private let title: LocalizedStringResource
    private let color: Binding<RGBAColor?>
    private let standard: Color

    /// Creates a well.
    ///
    /// - Parameters:
    ///   - title: What the colour is for, read by VoiceOver.
    ///   - color: The colour the user picked, or nil for the standard one. Written at once, and many
    ///     times while a colour is dragged in the Colours window.
    ///   - standard: The colour used until the user picks one.
    public init(_ title: LocalizedStringResource, color: Binding<RGBAColor?>, standard: Color) {
        self.title = title
        self.color = color
        self.standard = standard
    }

    /// The well.
    public var body: some View {
        MinimalColorWell(title: title, color: color, standard: standard)
            .fixedSize()
            // Beside a label, its middle is level with the middle of the text.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Self.textMiddle }
    }

    /// How far the middle of a form's text is above its baseline.
    private nonisolated static var textMiddle: CGFloat {
        NSFont.systemFont(ofSize: NSFont.systemFontSize).capHeight / 2
    }
}

private struct MinimalColorWell: NSViewRepresentable {
    let title: LocalizedStringResource
    let color: Binding<RGBAColor?>
    let standard: Color

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSColorWell {
        let well = OpaqueColorWell(frame: .zero)
        well.colorWellStyle = .minimal
        // The crossed-out swatch works only in a well with opacity.
        well.supportsAlpha = true
        well.target = context.coordinator
        well.action = #selector(Coordinator.picked(_:))
        well.menu = context.coordinator.menu(for: well)
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.color = color
        context.coordinator.standard = Self.opaque(standard, in: context.environment)
        well.setAccessibilityLabel(String(localized: title))
        well.isEnabled = context.environment.isEnabled
        context.coordinator.show(in: well)
    }

    /// The Colours window stays open when a page goes; what is picked there must not change a colour
    /// that nobody sees. macOS sees to it when a window closes.
    ///
    /// Only for a well in use: for any other, macOS would make the Colours window first, whose wheel takes
    /// 400 MB for a while.
    static func dismantleNSView(_ well: NSColorWell, coordinator: Coordinator) {
        if well.isActive { well.deactivate() }
    }

    /// `color` as it looks on the page: macOS's text colours are partly see-through, and a well
    /// would show them as black or white.
    private static func opaque(_ color: Color, in environment: EnvironmentValues) -> RGBAColor? {
        guard let top = Color(color.resolve(in: environment)).rgbaColor,
            let page = Color(Color(nsColor: .windowBackgroundColor).resolve(in: environment)).rgbaColor
        else { return nil }
        func mix(_ part: KeyPath<RGBAColor, Double>) -> Double {
            top[keyPath: part] * top.alpha + page[keyPath: part] * (1 - top.alpha)
        }
        return RGBAColor(red: mix(\.red), green: mix(\.green), blue: mix(\.blue))
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuItemValidation {
        var color: Binding<RGBAColor?>?
        var standard: RGBAColor?

        private weak var well: NSColorWell?

        func menu(for well: NSColorWell) -> NSMenu {
            self.well = well
            let menu = NSMenu()
            let item = menu.addItem(
                withTitle: String(localized: "Use Standard Colour", bundle: .module), action: #selector(useStandard),
                keyEquivalent: "")
            item.target = self
            return menu
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool { color?.wrappedValue != nil }

        @objc private func useStandard() {
            color?.wrappedValue = nil
            if let well { show(nil, in: well) }
        }

        @objc func picked(_ well: NSColorWell) {
            guard let picked = Color(nsColor: well.color).rgbaColor else { return }
            // The crossed-out swatch gives a clear colour.
            let color = picked.alpha == 0 ? nil : RGBAColor(red: picked.red, green: picked.green, blue: picked.blue)
            self.color?.wrappedValue = color
            // Not left to the next update: going back to the standard colour twice changes nothing,
            // so none would come, and the well would stay clear.
            show(color, in: well)
        }

        func show(in well: NSColorWell) {
            show(color?.wrappedValue, in: well)
        }

        private func show(_ color: RGBAColor?, in well: NSColorWell) {
            guard let shown = color ?? standard else { return }
            // Compared as saved: setting the same colour, rounded, would move the Colours window's
            // controls under the pointer.
            guard Color(nsColor: well.color).rgbaColor?.hex != shown.hex else { return }
            well.color = NSColor(shown.color)
        }
    }
}

/// A well that offers no opacity in the Colours window although it supports it, and that the space
/// bar opens, like a button.
private final class OpaqueColorWell: NSColorWell {
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { performClick(nil) } else { super.keyDown(with: event) }
    }

    override func activate(_ exclusive: Bool) {
        super.activate(exclusive)
        NSColorPanel.shared.showsAlpha = false
    }
}
