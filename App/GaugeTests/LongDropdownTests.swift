import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins that the window grows for a preview that is longer than the options beside it, whatever the
/// app's own modules show: `SettingsWindowSizerTests` measures those.
@MainActor
@Suite(.serialized)
final class LongDropdownTests: ModulePageTests {
    /// A dropdown is 320 points wide and its preview 246.
    private static let scale: CGFloat = 246 / 320

    @Test(arguments: [900, 1100] as [CGFloat])
    func theWindowGrowsToTheEndOfThePreview(dropdown: CGFloat) async throws {
        let feature = PageFeature<AlphaID>()
        feature.detailView = AnyView(Color.clear.frame(width: 320, height: dropdown))
        let window = try await open(feature)
        defer { window.close() }
        let needed = 20 + dropdown * Self.scale + 20
        #expect(await waitUntil { abs(window.contentLayoutRect.height - needed) <= 1 })
        let preview = try #require(window.contentView?.firstPreview)
        #expect((20...21).contains(preview.convert(preview.bounds, to: nil).minY))
    }

    /// macOS makes each of a form's switches a few points too high at first. The window must neither
    /// keep that room below the options nor move twice.
    @Test func theWindowGrowsOnceToTheEndOfOptionsWithSwitches() async throws {
        let (page, clock) = (PageState(), TestClock())
        let window = try await open(SwitchesFeature(), page, clock: clock)
        defer { window.close() }
        let steps = Steps(of: window)
        // As when a tab is clicked: the switches come into a window that is there already.
        page.isOpen = true
        try await clock.isLeftAlone()
        #expect(steps.count == 0)
        await clock.advance(by: 0.11)
        #expect(steps.count == 1)
        let groups = AccessibilityElement(of: window).all.filter { $0.role == NSAccessibility.Role.group.rawValue }
            .map { window.convertFromScreen($0.frame) }.filter { $0.width == 374 }
        #expect((20...21).contains(try #require(groups.map(\.minY).min())))
    }

    /// The Dropdown tab of `feature`, once `page` is open, in a window with a sizer of its own.
    private func open(
        _ feature: any Feature, _ page: PageState = PageState(isOpen: true), clock: TestClock? = nil
    ) async throws -> NSWindow {
        let customization = customization()
        let model = makeModel([feature])
        // More room than any screen has, so nothing but the page decides.
        var mac = SettingsWindowSizer.Mac(
            reducesMotion: { true }, isMouseDown: { false },
            room: { _ in CGRect(x: -3000, y: -3000, width: 6000, height: 6000) })
        clock?.set(in: &mac)
        let sizer = SettingsWindowSizer(mac: mac)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 686, height: 588), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(
            rootView: PageView(page: page) {
                DropdownTab(model: model, module: model.modules[0], customization: customization)
            }
            .environment(DropdownHotkeys(featureIDs: ["alpha"], store: MemoryHotkeyStore(), setActions: { _ in }))
            .environment(\.settingsWindowSizer, sizer))
        // The window decides how large it is, as in Settings.
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        sizer.follow(window)
        if !page.isOpen { try await Task.sleep(for: .milliseconds(300)) }
        return window
    }
}

/// Whether the page is there yet.
@MainActor @Observable
private final class PageState {
    var isOpen: Bool

    init(isOpen: Bool = false) { self.isOpen = isOpen }
}

private struct PageView<Content: View>: View {
    let page: PageState
    @ViewBuilder let content: Content

    var body: some View {
        if page.isOpen { content } else { Color.clear }
    }
}

/// A module with so many switches on its Dropdown tab that the options are longer than the window.
@MainActor
private final class SwitchesFeature: Feature {
    static let id: FeatureID = "alpha"
    static let displayName: LocalizedStringResource = "Alpha"
    static let symbolName = "circle"

    let isAvailable = true
    let menuBarItems: [MenuBarItem] = []
    var detailView: AnyView { AnyView(Color.clear.frame(width: 320, height: 40)) }
    var settingsView: AnyView? { nil }
    func settingsSections(in tab: SettingsTab) -> AnyView? {
        guard tab == .dropdown else { return nil }
        return AnyView(
            Section {
                ForEach(0..<14, id: \.self) { index in
                    Toggle(isOn: .constant(true)) { Text(verbatim: "Switch \(index)") }
                }
            })
    }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
