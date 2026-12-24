/// What is known about updates since Gauge was opened.
///
/// Sparkle shows every step in its own windows. This is what About says meanwhile, and after they
/// are closed.
enum UpdateState: Equatable {
    /// No check has ended yet.
    case unknown
    case checking
    case upToDate
    /// There is a newer version, but not for this Mac; Sparkle says why, if it knows.
    case noUpdate(reason: String?)
    case available(version: String)
    case downloading(version: String)
    /// Downloaded; it is installed when the user says so, or when Gauge quits.
    case readyToInstall(version: String)
    case checkFailed(reason: String)
    case updateFailed(reason: String)

    /// Something that happens in Sparkle.
    enum Event {
        case checkStarted
        case found(version: String)
        /// ``upToDate`` or ``noUpdate(reason:)``.
        case foundNothing(UpdateState)
        case downloadStarted(version: String)
        case downloadCancelled
        case downloaded(version: String)
        case ended(End)
    }

    /// How a check, with the update that may follow it, ends.
    enum End: Equatable {
        case done
        case cancelled
        case failed(reason: String)
    }

    /// The update that is offered, being downloaded or ready.
    var version: String? {
        switch self {
        case .available(let version), .downloading(let version), .readyToInstall(let version): version
        case .unknown, .checking, .upToDate, .noUpdate, .checkFailed, .updateFailed: nil
        }
    }

    /// Moves on to where `event` leads.
    mutating func follow(_ event: Event) {
        switch event {
        case .checkStarted: self = .checking
        case .found(let version): self = .available(version: version)
        case .foundNothing(let state): self = state
        case .downloadStarted(let version): self = .downloading(version: version)
        case .downloaded(let version): self = .readyToInstall(version: version)
        case .downloadCancelled: goBackToTheOffer()
        case .ended(.failed(let reason)):
            self = self == .checking ? .checkFailed(reason: reason) : .updateFailed(reason: reason)
        case .ended(.cancelled): goBackToTheOffer()
        // What was found stays; a check that ended without a finding says nothing.
        case .ended(.done): if self == .checking { self = .unknown }
        }
    }

    private mutating func goBackToTheOffer() {
        if case .downloading(let version) = self { self = .available(version: version) }
        if self == .checking { self = .unknown }
    }
}
