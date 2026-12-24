import GaugeCore

/// Keeps modules running for as long as it exists, even with nothing of them in the menu bar: while
/// a dropdown shows a line of another module, or Settings previews a dropdown.
///
/// Get one from ``StatusBarController/holdRunning(_:)`` and let go of it when the view is gone.
@MainActor
final class ModuleHold {
    /// What a hold keeps running.
    struct Modules {
        let ids: Set<FeatureID>
        /// Whether it is only for a look, as that of a preview in Settings.
        let onlyToLook: Bool
        /// Whether also the ones that are off.
        let evenIfOff: Bool
    }

    /// The modules held.
    let modules: Modules
    private weak var controller: StatusBarController?

    fileprivate init(_ modules: Modules, controller: StatusBarController) {
        self.modules = modules
        self.controller = controller
    }

    isolated deinit {
        controller?.releaseHold(ObjectIdentifier(self))
    }
}

extension StatusBarController {
    /// Runs the modules `featureIDs` until the returned hold is let go. Several can hold the same
    /// module. One that is off or not on this Mac isn't started, and while monitoring is paused one
    /// waits for resume, as always.
    ///
    /// With `onlyToLook`, for a preview, a module that nothing else needs is told to read only
    /// (``Feature/setReadOnly(_:)``). With `evenIfOff` a module that is off is run too, for Welcome, which
    /// shows what it would look like on; that is only a look as well.
    func holdRunning(
        _ featureIDs: Set<FeatureID>, onlyToLook: Bool = false, evenIfOff: Bool = false
    ) -> ModuleHold {
        let modules = ModuleHold.Modules(ids: featureIDs, onlyToLook: onlyToLook || evenIfOff, evenIfOff: evenIfOff)
        let hold = ModuleHold(modules, controller: self)
        heldModules[ObjectIdentifier(hold)] = modules
        updateRunningFeatures()
        return hold
    }

    fileprivate func releaseHold(_ id: ObjectIdentifier) {
        heldModules[id] = nil
        updateRunningFeatures()
    }
}
