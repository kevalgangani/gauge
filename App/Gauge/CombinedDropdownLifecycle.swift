import GaugeCore
import GaugeUI

/// Tells the features of the open Combined dropdown that their dropdown is open, as a module's
/// own dropdown does, so each samples what its block needs (top processes and so on).
///
/// While monitoring is paused the dropdown opens on the last values and only the features that go on
/// then are told (``Feature/hearsOfItsDropdown(isPaused:)``).
/// When a module's name is clicked, its full dropdown replaces the Combined one: the other
/// features are told their dropdown closed.
@MainActor
final class CombinedDropdownLifecycle {
    /// The features told `detailDidOpen()` and not yet `detailDidClose()`, top to bottom.
    private(set) var openFeatures: [any Feature] = []
    /// The module whose full dropdown has replaced the Combined one, until that closes.
    private(set) var focused: (any Feature)?

    /// The Combined dropdown opened showing `features`. macOS reports that half a second late; when a
    /// module's dropdown has replaced it by then, the others aren't on screen and hear nothing.
    func open(_ features: [any Feature], isPaused: Bool) {
        guard focused == nil else { return }
        close()
        openFeatures = features.filter { $0.hearsOfItsDropdown(isPaused: isPaused) }
        for feature in openFeatures { feature.detailDidOpen() }
    }

    /// `feature`'s full dropdown replaced the Combined one: the others are closed, and
    /// `feature` is told it is open if it wasn't (and it hears of it now).
    func focus(on feature: any Feature, isPaused: Bool) {
        focused = feature
        let others = openFeatures.filter { $0 !== feature }
        let wasOpen = others.count != openFeatures.count
        openFeatures = []
        for other in others { other.detailDidClose() }
        if wasOpen {
            openFeatures = [feature]
        } else if feature.hearsOfItsDropdown(isPaused: isPaused) {
            openFeatures = [feature]
            feature.detailDidOpen()
        }
    }

    /// The dropdown closed: every feature still open is told.
    func close() {
        focused = nil
        let open = openFeatures
        openFeatures = []
        for feature in open { feature.detailDidClose() }
    }
}

extension Feature {
    /// Whether to tell the feature that its dropdown opened. While monitoring is paused a dropdown
    /// shows the last values and samples nothing, except for a feature that goes on then, such as the
    /// Clock. One that was told is also told when the dropdown closes, whatever happened in between.
    func hearsOfItsDropdown(isPaused: Bool) -> Bool { !isPaused || startsWhilePaused }
}
