import GaugeCore

/// Keeps modules running for as long as it exists, even with nothing of them in the menu bar: while
/// a dropdown shows a line of another module, or Settings previews a dropdown.
///
/// Get one from ``StatusBarController/holdRunning(_:)`` and let go of it when the view is gone.
@MainActor
final class ModuleHold {
    /// The modules held.
    let featureIDs: Set<FeatureID>
    private weak var controller: StatusBarController?

    fileprivate init(_ featureIDs: Set<FeatureID>, controller: StatusBarController) {
        self.featureIDs = featureIDs
        self.controller = controller
    }

    isolated deinit {
        controller?.releaseHold(ObjectIdentifier(self))
    }
}

/// What a ``ModuleHold`` keeps running.
struct HeldModules {
    let featureIDs: Set<FeatureID>
    /// Whether it is only for a look, as that of a preview in Settings.
    let onlyToLook: Bool
}

extension StatusBarController {
    /// Runs the modules `featureIDs` until the returned hold is let go. Several can hold the same
    /// module. One that is off or not on this Mac isn't started, and while monitoring is paused one
    /// waits for resume, as always.
    ///
    /// With `onlyToLook`, for a preview, a module that nothing else needs is told to read only
    /// (``Feature/setReadOnly(_:)``).
    func holdRunning(_ featureIDs: Set<FeatureID>, onlyToLook: Bool = false) -> ModuleHold {
        let hold = ModuleHold(featureIDs, controller: self)
        heldModules[ObjectIdentifier(hold)] = HeldModules(featureIDs: featureIDs, onlyToLook: onlyToLook)
        updateRunningFeatures()
        return hold
    }

    fileprivate func releaseHold(_ id: ObjectIdentifier) {
        heldModules[id] = nil
        updateRunningFeatures()
    }
}
