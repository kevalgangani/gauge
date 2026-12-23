import ApplicationServices
import CoreGraphics

/// What the switcher asks an app to do. Everything here waits for the app, on its own thread.
extension AppProbe {
    /// Takes `window` out of the Dock, if it is there.
    func restore(_ window: CGWindowID) {
        guard let element = elements[window] else { return }
        guard element.attribute(kAXMinimizedAttribute).value as? Bool != false else { return }
        _ = element.set(kAXMinimizedAttribute, to: false)
    }

    /// Makes `window` the app's main one, which is the one that gets the keyboard when the app
    /// becomes active, and puts it in front of the app's others.
    func makeMain(_ window: CGWindowID) {
        guard let element = elements[window] else { return }
        _ = element.set(kAXMainAttribute, to: true)
        _ = element.perform(kAXRaiseAction)
    }

    /// Makes the app active, with all its windows, as only public calls can.
    func comeForward() {
        _ = app.set(kAXFrontmostAttribute, to: true)
    }

    /// Ends the fullscreen state of `window`. The window goes on changing for a moment after.
    func leaveFullscreen(_ window: CGWindowID) {
        _ = elements[window]?.set(AccessibilityName.fullscreen, to: false)
    }

    /// Whether `window` is fullscreen now; nil when the app doesn't say.
    func isFullscreen(_ window: CGWindowID) -> Bool? {
        elements[window]?.attribute(AccessibilityName.fullscreen).value as? Bool
    }

    /// Whether `window` has a close button that works now, which it hasn't while fullscreen.
    func canClose(_ window: CGWindowID) -> Bool { closeButton(of: window) != nil }

    private func closeButton(of window: CGWindowID) -> AccessibilityElement? {
        guard let button = elements[window]?.element(kAXCloseButtonAttribute).value,
            button.attribute(kAXEnabledAttribute).value as? Bool != false
        else { return nil }
        return button
    }

    /// Presses the close button of `window`. False when it has none that works.
    func pressClose(_ window: CGWindowID) -> Bool {
        guard let button = closeButton(of: window) else { return false }
        switch button.perform(kAXPressAction) {
        // An app that asks whether to save answers only after that.
        case .success, .cannotComplete: return true
        default: return false
        }
    }
}
