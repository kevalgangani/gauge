import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins the colour well of Settings: it shows the saved colour or the standard one, saves what is
/// picked, takes the crossed-out swatch as "back to standard", and lets go of the Colours window
/// when nobody can see it any more.
@Suite(.serialized) @MainActor struct ColorWellTests {
    private let model = WellModel()
    private let red = RGBAColor(red: 1, green: 0, blue: 0)

    // MARK: - What it shows

    @Test func itShowsTheSavedColourOrTheStandardOne() async throws {
        let (window, well) = try host()
        defer { window.close() }
        #expect(shown(well) == shade(.blue))
        model.color = red
        #expect(await settles(window) { shown(well) == red.hex })
        model.color = nil
        #expect(await settles(window) { shown(well) == shade(.blue) })
        #expect(well.accessibilityLabel() == "User")
        #expect(well.isEnabled)
    }

    /// macOS's text colours are partly see-through, which a well shows as black or white.
    @Test(arguments: [ColorScheme.light, .dark])
    func aSeeThroughStandardColourLooksAsItDoesOnThePage(scheme: ColorScheme) throws {
        model.standard = .secondary
        let (window, well) = try host(scheme)
        defer { window.close() }
        let color = try #require(well.color.usingColorSpace(.sRGB))
        #expect(color.alphaComponent == 1)
        #expect(color.redComponent > 0.3 && color.redComponent < 0.75)
    }

    // MARK: - Picking

    @Test func aPickedColourIsSavedWithoutOpacity() throws {
        let (window, well) = try host()
        defer { window.close() }
        pick(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), in: well)
        #expect(model.saves.map { $0?.hex } == ["#FF0000FF"])
        pick(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 0.4), in: well)
        #expect(model.saves.map { $0?.hex } == ["#FF0000FF", "#00FF00FF"])
        #expect(shown(well) == "#00FF00FF")
    }

    @Test func theCrossedOutSwatchGoesBackToTheStandardColour() async throws {
        model.color = red
        let (window, well) = try host()
        defer { window.close() }
        pick(.clear, in: well)
        #expect(model.saves == [nil])
        #expect(shown(well) == shade(.blue))
        // Again: nothing changes, and the well must not stay empty.
        pick(.clear, in: well)
        #expect(await settles(window) { shown(well) == shade(.blue) })
        // macOS switches that swatch off in a well without opacity.
        #expect(well.supportsAlpha)
    }

    @Test func theMenuGoesBackToTheStandardColour() async throws {
        let (window, well) = try host()
        defer { window.close() }
        let menu = try #require(well.menu)
        menu.update()
        #expect(menu.items.map(\.title) == ["Use Standard Colour"])
        // Nothing to go back from.
        #expect(!menu.items[0].isEnabled)
        model.color = red
        #expect(await settles(window) { shown(well) == red.hex })
        menu.update()
        #expect(menu.items[0].isEnabled)
        menu.performActionForItem(at: 0)
        #expect(model.saves == [nil])
        #expect(shown(well) == shade(.blue))
    }

    /// Where keyboard navigation is on, Tab reaches the well as it does a button.
    @Test func theSpaceBarOpensThePopover() async throws {
        let (window, well) = try host()
        defer { window.close() }
        window.setFrameOrigin(CGPoint(x: -6000, y: 200))
        #expect(well.acceptsFirstResponder && window.makeFirstResponder(well))
        #expect(!well.isActive)
        let space = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)
        well.keyDown(with: try #require(space))
        // The well takes the colours that are picked, and it is the popover that picks them.
        #expect(await settles(window) { well.isActive })
        #expect(!NSColorPanel.shared.isVisible)
    }

    // MARK: - The Colours window

    @Test func theColoursWindowOffersNoOpacityAndChangesTheColour() async throws {
        let (window, well) = try host()
        defer { window.close() }
        openColoursWindow(for: well)
        defer { NSColorPanel.shared.close() }
        #expect(!NSColorPanel.shared.showsAlpha)
        NSColorPanel.shared.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        #expect(await settles(window) { model.color == red })
    }

    @Test(arguments: [true, false])
    func aWellNobodySeesLetsGoOfTheColoursWindow(byClosing: Bool) async throws {
        let (window, well) = try host()
        defer { window.close() }
        openColoursWindow(for: well)
        defer { NSColorPanel.shared.close() }
        #expect(well.isActive)
        if byClosing { window.close() } else { model.isShown = false }
        #expect(await settles(window) { !well.isActive })
        NSColorPanel.shared.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.saves.isEmpty)
    }

    // MARK: - Helpers

    private func host(_ scheme: ColorScheme = .light) throws -> (NSWindow, NSColorWell) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.alphaValue = 0
        let view = NSHostingView(rootView: WellHost(model: model))
        window.contentView = view
        window.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        return (window, try #require(view.colorWell))
    }

    /// What macOS does when a swatch is clicked or the Colours window's colour changes.
    private func pick(_ color: NSColor, in well: NSColorWell) {
        well.color = color
        well.sendAction(well.action, to: well.target)
    }

    private func openColoursWindow(for well: NSColorWell) {
        NSColorPanel.shared.alphaValue = 0
        well.activate(true)
    }

    private func shown(_ well: NSColorWell) -> String? { Color(nsColor: well.color).rgbaColor?.hex }

    /// `color` in the light appearance.
    private func shade(_ color: Color) -> String? {
        var environment = EnvironmentValues()
        environment.colorScheme = .light
        return Color(color.resolve(in: environment)).rgbaColor?.hex
    }

    private func settles(_ window: NSWindow, _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}

@MainActor @Observable
private final class WellModel {
    var color: RGBAColor?
    var standard = Color.blue
    var isShown = true
    /// Every colour the well saved, in turn.
    var saves: [RGBAColor?] = []
}

private struct WellHost: View {
    let model: WellModel

    var body: some View {
        if model.isShown {
            ColorWell(
                "User",
                color: Binding(
                    get: { model.color },
                    set: {
                        model.saves.append($0)
                        model.color = $0
                    }), standard: model.standard)
        } else {
            Text(verbatim: "Another page")
        }
    }
}

extension NSView {
    /// The first colour well below this view.
    fileprivate var colorWell: NSColorWell? {
        for view in subviews {
            if let well = view as? NSColorWell ?? view.colorWell { return well }
        }
        return nil
    }
}
