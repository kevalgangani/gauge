import SwiftUI

extension EnvironmentValues {
    /// Whether the view is only a picture of itself, such as a dropdown previewed in Settings. What
    /// watches the pointer through AppKit, which knows nothing of `allowsHitTesting(_:)`, stays
    /// quiet then. Set it with ``SwiftUICore/View/asPicture()``.
    @Entry public var isPicture = false
}

extension View {
    /// Shows the view as a picture of itself: live and in full colour, but it reacts to neither the
    /// pointer nor the keyboard, and VoiceOver skips it.
    public func asPicture() -> some View {
        environment(\.isPicture, true)
            // Keeps Tab out of everything inside, without dimming it as `disabled(_:)` does.
            .focusable(false)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
