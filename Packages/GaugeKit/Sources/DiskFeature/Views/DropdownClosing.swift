import AppKit
import SwiftUI

/// Calls `closed` when the window it is in goes away. A dropdown opened while monitoring is
/// paused is never told to its feature, so its view has to notice for itself.
struct DropdownClosing: NSViewRepresentable {
    let closed: @MainActor () -> Void

    func makeNSView(context: Context) -> ClosingView { ClosingView(closed: closed) }
    func updateNSView(_ view: ClosingView, context: Context) {}

    final class ClosingView: NSView {
        private let closed: @MainActor () -> Void
        private var visibility: NSKeyValueObservation?
        private var hasWindow = false

        init(closed: @escaping @MainActor () -> Void) {
            self.closed = closed
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibility = window?.observe(\.isVisible, options: [.old, .new]) { [weak self] _, change in
                guard change.oldValue == true, change.newValue == false else { return }
                MainActor.assumeIsolated { self?.closed() }
            }
            if window == nil, hasWindow { closed() }
            hasWindow = window != nil
        }
    }
}
