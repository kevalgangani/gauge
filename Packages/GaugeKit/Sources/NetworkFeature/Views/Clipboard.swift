import AppKit
import Observation
import SwiftUI

extension EnvironmentValues {
    /// Puts an address on the clipboard. Tests replace it, so theirs stays as it was.
    var copyAddress: @MainActor (String) -> Void {
        get { self[CopyAddressKey.self] }
        set { self[CopyAddressKey.self] = newValue }
    }
}

/// Written out, not with `@Entry`, which makes the closure anew each time it is read: SwiftUI can't tell
/// that it is still the same one.
private struct CopyAddressKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { address in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
    }
}

/// Says "Copied" for a moment after an address was copied.
@MainActor
@Observable
final class CopyFeedback {
    private static let duration: Duration = .milliseconds(1_200)

    private(set) var isShown = false
    @ObservationIgnored private var reset: Task<Void, Never>?

    func show() {
        isShown = true
        reset?.cancel()
        reset = Task { [weak self] in
            try? await Task.sleep(for: Self.duration)
            guard !Task.isCancelled else { return }
            self?.isShown = false
        }
    }
}
