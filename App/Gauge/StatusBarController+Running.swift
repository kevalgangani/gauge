import GaugeCore
import GaugeUI

// MARK: - Running features

extension StatusBarController {
    /// Pauses the running features' own background work, after the sampler stopped.
    func pauseRunningFeatures() {
        for feature in features where startedFeatures.contains(feature.featureID) {
            feature.setPaused(true)
        }
    }

    /// Resumes every running feature in place from a fresh baseline, so the first value
    /// isn't measured over the pause and nothing it knew (a public address, a country) is
    /// lost. Then starts the features turned on during the pause.
    func resumeRunningFeatures() {
        resetBaselines()
        for feature in features where startedFeatures.contains(feature.featureID) {
            feature.setPaused(false)
        }
        let waiting = featuresWaitingForResume
        featuresWaitingForResume = []
        for feature in features where waiting.contains(feature.featureID) {
            setRunning(true, feature)
        }
        onResume?()
    }

    /// Has every running feature measure anew from its next sample. Also after the Mac slept: a rate over
    /// the night is none, and a counter may have started over meanwhile, which would add 4 GB to a total.
    func resetBaselines() {
        for feature in features where startedFeatures.contains(feature.featureID) { feature.resetBaseline() }
    }

    /// Fills the menu bar once Welcome has finished for the first time.
    func stopWaitingForWelcome() {
        guard isWaitingForWelcome else { return }
        isWaitingForWelcome = false
        reload()
    }

    /// Runs the modules that are needed now and stops the others, after a hold came or went.
    func updateRunningFeatures() {
        runFeatures(for: isWaitingForWelcome ? [] : MenuBarLayout.instances(features: features, settings: settings))
    }

    /// Runs the modules that are on and have one of `instances`, a reading in the Combined item,
    /// an alert or a ``ModuleHold``, and stops the others.
    func runFeatures(for instances: [MenuBarInstance]) {
        let forCombined = CombinedLayout.featureIDsToRun(features: features, settings: settings)
        featuresWithAlerts = []
        featuresRunningUnseen = []
        let held = heldModules.values.reduce(into: Set()) { $0.formUnion($1.ids) }
        let heldEvenIfOff = heldModules.values.filter(\.evenIfOff).reduce(into: Set()) { $0.formUnion($1.ids) }
        let inUse = heldModules.values.filter { !$0.onlyToLook }.reduce(into: Set()) { $0.formUnion($1.ids) }
        for feature in features where feature.isAvailable {
            let id = feature.featureID
            let isShown = instances.contains { $0.feature === feature } || forCombined.contains(id)
            let isOn = settings.isModuleEnabled(id)
            let hasAlert = isOn && !feature.alertItems(in: settings).isEmpty
            let isNeededUnseen = hasAlert || (isOn && held.contains(id)) || heldEvenIfOff.contains(id)
            if hasAlert { featuresWithAlerts.insert(id) }
            if isNeededUnseen && !isShown { featuresRunningUnseen.insert(id) }
            let isInUse = isOn && (isShown || hasAlert || inUse.contains(id))
            let isRunning = isInUse || isNeededUnseen
            // Told before it starts, and only after it stopped that this is over.
            if isRunning { setReadOnly(!isInUse, feature) }
            setRunning(isRunning, feature)
            if !isRunning { setReadOnly(false, feature) }
        }
    }

    /// Tells `feature` whether it runs only to be looked at, when that changes.
    private func setReadOnly(_ isReadOnly: Bool, _ feature: any Feature) {
        let id = feature.featureID
        guard isReadOnly != readOnlyFeatures.contains(id) else { return }
        if isReadOnly { readOnlyFeatures.insert(id) } else { readOnlyFeatures.remove(id) }
        feature.setReadOnly(isReadOnly)
    }

    /// Starts or stops `feature`. While monitoring is paused a feature isn't started, so it
    /// samples and looks up nothing: it waits for resume instead, unless it `startsWhilePaused`.
    func setRunning(_ running: Bool, _ feature: any Feature) {
        let id = feature.featureID
        if running, !startedFeatures.contains(id) {
            guard !pause.isPaused || feature.startsWhilePaused else {
                featuresWaitingForResume.insert(id)
                return
            }
            feature.start(sampler: sampler)
            startedFeatures.insert(id)
        } else if !running {
            featuresWaitingForResume.remove(id)
            guard startedFeatures.contains(id) else { return }
            feature.stop()
            startedFeatures.remove(id)
        }
    }

    /// Forgets which items were past their warning limit, except those of the `shown`
    /// instances, the Combined item's readings and the items with an alert: an item shown again
    /// much later is judged on what it reads then.
    func forgetUnwatchedWarnings(shown: [MenuBarInstance]) {
        let combined = shown.contains(where: \.isCombined) ? combinedEntries.map(\.item) : []
        let alerting = features.filter { featuresWithAlerts.contains($0.featureID) }
            .flatMap { $0.alertItems(in: settings) }
        warnings.keepOnly(Set((shown.compactMap(\.item) + combined + alerting).map(\.id)))
    }
}
