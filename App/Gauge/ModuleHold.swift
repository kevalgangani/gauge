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
    /// waits for resume, as always. With `evenIfOff` a module that is off is run too, for Welcome, which
    /// shows what it would look like on.
    func holdRunning(_ featureIDs: Set<FeatureID>, evenIfOff: Bool = false) -> ModuleHold {
        let hold = ModuleHold(ModuleHold.Modules(ids: featureIDs, evenIfOff: evenIfOff), controller: self)
        heldModules[ObjectIdentifier(hold)] = hold.modules
        updateRunningFeatures()
        return hold
    }

    fileprivate func releaseHold(_ id: ObjectIdentifier) {
        heldModules[id] = nil
        updateRunningFeatures()
    }
}
