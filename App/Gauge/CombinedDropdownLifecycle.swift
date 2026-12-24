import GaugeCore
import GaugeUI

/// Tells the features of the open Combined dropdown what of them is on screen, so each reads only that:
/// every module's summary, and the whole of the one whose block is open.
///
/// While monitoring is paused the dropdown opens on the last values and only the features that go on
/// then are told (``Feature/hearsOfItsDropdown(isPaused:)``).
/// A module's own dropdown can take the place of the Combined one, and lead back to it.
@MainActor
final class CombinedDropdownLifecycle {
    /// The features told `summaryDidOpen()` and not yet `summaryDidClose()`, top to bottom.
    private(set) var summarized: [any Feature] = []
    /// The feature told `detailDidOpen()` and not yet `detailDidClose()`: that of the open block, or
    /// ``focused``.
    private(set) var detailed: (any Feature)?
    /// The module whose dropdown has replaced the Combined one, until that closes or it leads back.
    private(set) var focused: (any Feature)?

    /// The Combined dropdown opened showing `features`. macOS reports that half a second late; when a
    /// module's dropdown has replaced it by then, the others aren't on screen and hear nothing.
    func open(_ features: [any Feature], isPaused: Bool) {
        guard focused == nil else { return }
        summarize(features, isPaused: isPaused)
    }

    /// The block of `feature` was opened, or with nil the open one closed.
    func openBlock(of feature: (any Feature)?, isPaused: Bool) {
        guard focused == nil else { return }
        detail(feature, isPaused: isPaused)
    }

    /// `feature`'s dropdown replaced the Combined one, or that of another module.
    func focus(on feature: any Feature, isPaused: Bool) {
        focused = feature
        // First, so a module that was on screen already doesn't stop in between.
        detail(feature, isPaused: isPaused)
        summarize([], isPaused: isPaused)
    }

    /// The Combined dropdown is back, showing `features` with the block of `feature` open, or none.
    func unfocus(showing features: [any Feature], openBlock feature: (any Feature)?, isPaused: Bool) {
        focused = nil
        summarize(features, isPaused: isPaused)
        detail(feature, isPaused: isPaused)
    }

    /// The dropdown closed: every feature that still thinks it is on screen is told.
    func close() {
        focused = nil
        detail(nil, isPaused: false)
        summarize([], isPaused: false)
    }

    private func summarize(_ features: [any Feature], isPaused: Bool) {
        let last = summarized
        summarized = features.filter { $0.hearsOfItsDropdown(isPaused: isPaused) }
        for feature in summarized where !last.contains(where: { $0 === feature }) { feature.summaryDidOpen() }
        for feature in last where !summarized.contains(where: { $0 === feature }) { feature.summaryDidClose() }
    }

    private func detail(_ feature: (any Feature)?, isPaused: Bool) {
        let last = detailed
        guard feature !== last else { return }
        detailed = feature.flatMap { $0.hearsOfItsDropdown(isPaused: isPaused) ? $0 : nil }
        detailed?.detailDidOpen()
        last?.detailDidClose()
    }
}

extension Feature {
    /// Whether to tell the feature that its dropdown opened. While monitoring is paused a dropdown
    /// shows the last values and samples nothing, except for a feature that goes on then, such as the
    /// Clock. One that was told is also told when the dropdown closes, whatever happened in between.
    func hearsOfItsDropdown(isPaused: Bool) -> Bool { !isPaused || startsWhilePaused }
}
