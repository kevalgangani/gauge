import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// A module's dropdown beside its options: the real one with live readings, made smaller.
///
/// It is a picture: it can't be clicked, scrolled or reached with the keyboard, and VoiceOver skips
/// it, as the options say the same.
struct DropdownPreview: View {
    let model: SettingsModel
    let module: SettingsModel.Module
    /// Whether anything of a window can be seen.
    let canBeSeen: (NSWindow) -> Bool
    @State private var detail: PreviewedDetail

    /// How wide the preview is.
    static let width: CGFloat = 246
    private static let scale = width / DropdownContainer<EmptyView, EmptyView>.width
    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    /// Tests pass their own `canBeSeen`: whether their windows can is up to what else is on screen.
    init(
        model: SettingsModel, module: SettingsModel.Module,
        canBeSeen: @escaping (NSWindow) -> Bool = {
            $0.isVisible && $0.occlusionState.contains(.visible)
        }
    ) {
        self.model = model
        self.module = module
        self.canBeSeen = canBeSeen
        _detail = State(initialValue: PreviewedDetail(feature: module.feature, controller: model.controller))
    }

    var body: some View {
        module.feature.detailView
            .modifier(
                DropdownEnvironment.picture(of: module.feature, in: model.controller, isLooking: detail.isInWindow)
            )
            // As tall as it likes: the page scrolls.
            .environment(\.dropdownVisibleHeight, 10_000)
            .scaleEffect(Self.scale, anchor: .topLeading)
            .modifier(ScaledSize(scale: Self.scale))
            .background(.background, in: Self.shape)
            .clipShape(Self.shape)
            .overlay { Self.shape.strokeBorder(.separator) }
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .asPicture()
            .background { WindowPresence(detail: detail, canBeSeen: canBeSeen) }
            .onChange(of: model.isModuleEnabled(module.id), initial: true) { _, isOn in detail.isOn = isOn }
            // Like the dropdown, which shows the last values while monitoring is paused.
            .onChange(of: module.feature.hearsOfItsDropdown(isPaused: model.isPaused), initial: true) { _, isRead in
                detail.isRead = isRead
            }
    }
}

/// Takes only the room that a view drawn at `scale`, from its top left corner, fills.
private struct ScaledSize: ViewModifier {
    let scale: CGFloat

    func body(content: Content) -> some View {
        ScaledLayout(scale: scale) { content }
    }
}

private struct ScaledLayout: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .unspecified)
    }
}

/// Runs a feature while its detail is on screen, also with nothing of it in the menu bar, and tells
/// it exactly once that the detail is there and exactly once that it is gone.
///
/// The view can go in several ways: another tab or page takes its place, or the Settings window
/// closes, which keeps its views, is covered by another or left behind on another Space.
@MainActor
@Observable
final class PreviewedDetail {
    @ObservationIgnored private let feature: any Feature
    @ObservationIgnored private let controller: StatusBarController
    /// Keeps the feature running, and with it the modules its dropdown has a line of. Also while
    /// monitoring is paused: a feature that is stopped forgets the values the preview still shows.
    @ObservationIgnored private var hold: ModuleHold?
    @ObservationIgnored private var isOpen = false

    /// Whether the preview is in a window that can be seen.
    var isInWindow = false {
        didSet { update() }
    }
    /// Whether the module is on.
    var isOn = false {
        didSet { update() }
    }
    /// Whether the module takes readings for its dropdown now, which it doesn't while paused.
    var isRead = false {
        didSet { update() }
    }

    init(feature: any Feature, controller: StatusBarController) {
        self.feature = feature
        self.controller = controller
    }

    private func update() {
        let isShown = isInWindow && isOn
        // It runs before it hears of its detail, and until after it heard that it is gone.
        if isShown, hold == nil { hold = controller.holdDropdown(of: feature, onlyToLook: true) }
        let shouldBeOpen = isShown && isRead
        if shouldBeOpen != isOpen {
            isOpen = shouldBeOpen
            if shouldBeOpen { feature.previewDidOpen() } else { feature.previewDidClose() }
        }
        if !isShown { hold = nil }
    }
}

/// An invisible view that knows whether it is in a window that can be seen, which `onAppear` and
/// `onDisappear` don't say for a window that was closed or is covered.
struct WindowPresence: NSViewRepresentable {
    let detail: PreviewedDetail
    let canBeSeen: (NSWindow) -> Bool

    func makeNSView(context: Context) -> PresenceView { PresenceView(detail: detail, canBeSeen: canBeSeen) }
    func updateNSView(_ view: PresenceView, context: Context) {}

    final class PresenceView: NSView {
        private let detail: PreviewedDetail
        private let canBeSeen: (NSWindow) -> Bool
        private var visibility: NSKeyValueObservation?

        init(detail: PreviewedDetail, canBeSeen: @escaping (NSWindow) -> Bool) {
            self.detail = detail
            self.canBeSeen = canBeSeen
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            visibility = window?.observe(\.isVisible) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.update() }
            }
            if let window {
                center.addObserver(
                    self, selector: #selector(update), name: NSWindow.didChangeOcclusionStateNotification,
                    object: window)
            }
            update()
        }

        @objc private func update() {
            detail.isInWindow = !isHiddenOrHasHiddenAncestor && (window.map(canBeSeen) ?? false)
        }

        // Its page is hidden while another tab is open.
        override func viewDidHide() {
            super.viewDidHide()
            update()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            update()
        }
    }
}
