import AppKit
import Observation
import SwiftUI

extension EnvironmentValues {
    /// Puts an address on the clipboard. Tests replace it, so theirs stays as it was.
    @Entry var copyAddress: @MainActor (String) -> Void = { address in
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
