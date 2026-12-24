import AppKit
import Observation

/// Whether the Settings window holds its views. macOS keeps a closed Settings window with everything in it,
/// tens of megabytes, until Gauge quits. So a while after it was closed they are let go of, and made again
/// when it opens: at the same page, which the model knows.
@MainActor
@Observable
final class SettingsWindowContent {
    /// How long a closed window keeps its views, so opening it again soon is instant.
    static var holdAfterClosing: Duration = .seconds(10)

    private(set) var isHeld = true
    @ObservationIgnored private var visibility: NSKeyValueObservation?
    @ObservationIgnored private var release: Task<Void, Never>?

    /// Follows `window` from now on.
    func follow(_ window: NSWindow?) {
        release?.cancel()
        visibility = window?.observe(\.isVisible) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.windowChanged(isVisible: window.isVisible) }
        }
    }

    private func windowChanged(isVisible: Bool) {
        release?.cancel()
        guard !isVisible else {
            if !isHeld { isHeld = true }
            return
        }
        release = Task { [weak self] in
            try? await Task.sleep(for: Self.holdAfterClosing)
            guard !Task.isCancelled, let self else { return }
            isHeld = false
            await FreedMemory.giveBack()
        }
    }
}

/// Memory that was freed, but that the app still counts as its own.
enum FreedMemory {
    /// Hands it back to macOS, once the views that were just let go of are really gone. Left alone, it stays
    /// with the app until the Mac runs short of memory.
    static func giveBack() async {
        try? await Task.sleep(for: .seconds(1))
        malloc_zone_pressure_relief(nil, 0)
    }
}
