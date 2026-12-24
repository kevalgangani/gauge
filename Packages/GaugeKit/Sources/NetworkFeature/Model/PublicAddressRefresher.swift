import GaugeCore
import Observation

/// Keeps the public address current while the feature runs with "Show public IP address" on,
/// whether or not the dropdown is open, so the country flag item has something to show.
///
/// It looks both families up when it becomes active, then every ``interval`` and, after a
/// network change, once ``debounce`` has passed with no further change. When the service
/// doesn't answer a round of lookups, the next one waits ``initialBackoff``, doubling after
/// each failure up to ``maximumBackoff``; a success goes back to ``interval``. Stopping and
/// pausing (``setPaused(_:)``) cancel the timers and ask nothing, keeping the answers, the
/// country and what was planned: starting or resuming asks at once only if the next lookup came
/// due meanwhile, else waits for the rest of it. Turning the option off forgets everything
/// (``forget()``). It raises ``NetworkEvent/publicAddressChanged(_:_:)`` when an address differs
/// from the last one found, never for the first.
@MainActor
@Observable
final class PublicAddressRefresher {
    /// How often the address is asked while nothing changes.
    static let interval: Duration = .seconds(600)
    /// How long the network must stay unchanged before it is asked after a change.
    static let debounce: Duration = .seconds(2)
    /// The wait after the first failed round.
    static let initialBackoff: Duration = .seconds(30)
    /// The longest wait after failed rounds.
    static let maximumBackoff: Duration = .seconds(1_800)

    /// The country of the last address found (IPv4's, else IPv6's), as an ISO code; `nil`
    /// while off or when the service doesn't say.
    private(set) var countryCode: String?

    /// Called when ``countryCode`` appears or goes away, so the flag item is shown or hidden, and
    /// when the option it waits for changes.
    @ObservationIgnored var onCountryPresenceChange: (@MainActor () -> Void)?

    @ObservationIgnored private let model: PublicAddressModel
    @ObservationIgnored private let scheduler: any RefreshScheduling
    @ObservationIgnored private let events: NetworkEvents
    @ObservationIgnored private var subscription: NetworkEvents.Subscription?
    @ObservationIgnored private(set) var isActive = false
    /// Whether monitoring is paused: nothing is asked until it resumes.
    @ObservationIgnored private(set) var isPaused = false
    @ObservationIgnored private var timer: (any ScheduledWork)?
    @ObservationIgnored private var pendingChange: (any ScheduledWork)?
    @ObservationIgnored private var changedAt: ContinuousClock.Instant?
    @ObservationIgnored private(set) var nextBackoff = initialBackoff
    /// When the timer is due to ask next; `nil` before the first round ends.
    @ObservationIgnored private var nextLookupAt: ContinuousClock.Instant?
    @ObservationIgnored private var lastAddresses: [IPFamily: String] = [:]
    @ObservationIgnored private let logger = Log.logger(category: "network")

    init(model: PublicAddressModel, scheduler: any RefreshScheduling, events: NetworkEvents) {
        self.model = model
        self.scheduler = scheduler
        self.events = events
        model.onLookupsFinished = { [weak self] in self?.lookupsDidFinish() }
        model.onNetworkChange = { [weak self] in self?.answersWereDropped() }
        subscription = events.subscribe { [weak self] event in self?.networkDidChange(event) }
    }

    /// Starts or stops refreshing. Starting asks only when the next lookup is due, so stopping
    /// and starting again asks nothing sooner; stopping keeps the answers.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard active else {
            cancelTimers()
            return
        }
        guard !isPaused else { return }
        carryOn()
    }

    /// Forgets the answers and what was planned, for when the option is turned off.
    func forget() {
        cancelTimers()
        nextLookupAt = nil
        model.reset()
        lastAddresses = [:]
        nextBackoff = Self.initialBackoff
        setCountry(nil)
    }

    /// Pauses or resumes refreshing. Paused, the timers are cancelled and nothing is asked;
    /// a lookup already in flight finishes and is kept. Resumed, it carries on as after a start.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            cancelTimers()
            return
        }
        guard isActive else { return }
        carryOn()
    }

    /// Asks at once if the next lookup came due (or none was planned), else waits for the rest.
    private func carryOn() {
        guard !model.isLookingUp else { return }
        let remaining = nextLookupAt.map { $0 - scheduler.now } ?? .zero
        if remaining > .zero {
            scheduleLookup(after: remaining)
        } else {
            model.refreshNow()
        }
    }

    private func networkDidChange(_ event: NetworkEvent) {
        switch event {
        case .publicAddressChanged, .internetStatusChanged(isOnline: false): return
        default: askAfterDebounce()
        }
    }

    /// The model dropped its answers for the old network, and any lookup in flight with them, so
    /// nothing else would ask again. While paused, resuming asks at once.
    private func answersWereDropped() {
        nextLookupAt = nil
        askAfterDebounce()
    }

    private func askAfterDebounce() {
        guard isActive, !isPaused else { return }
        changedAt = scheduler.now
        pendingChange?.cancel()
        pendingChange = scheduler.schedule(after: Self.debounce) { [weak self] in self?.debounceDidEnd() }
    }

    /// Asks again unless a lookup has started since the change (the dropdown's own).
    private func debounceDidEnd() {
        pendingChange = nil
        guard isActive, !isPaused, let changedAt else { return }
        if let started = model.lastStartedAt, started >= changedAt { return }
        timer?.cancel()
        model.refreshNow()
    }

    private func lookupsDidFinish() {
        let answers = IPFamily.allCases.compactMap { family -> PublicAddressInfo? in
            (family == .ipv4 ? model.ipv4 : model.ipv6).info
        }
        record(answers)
        // An IPv6 address read from the Mac says nothing about the service, so on its own it
        // neither ends the backoff nor takes the country away.
        let served = answers.filter { !$0.isReadLocally }
        let delay: Duration
        if served.isEmpty {
            delay = nextBackoff
            nextBackoff = min(nextBackoff * 2, Self.maximumBackoff)
            logger.info("The service didn't answer; asking again in \(delay, privacy: .public)")
        } else {
            delay = Self.interval
            nextBackoff = Self.initialBackoff
            setCountry(served.first?.countryCode)
        }
        nextLookupAt = scheduler.now + delay
        guard isActive, !isPaused else { return }
        scheduleLookup(after: delay)
    }

    /// Asks again once `delay` has passed.
    private func scheduleLookup(after delay: Duration) {
        timer?.cancel()
        timer = scheduler.schedule(after: delay) { [weak self] in
            guard let self, self.isActive, !self.isPaused else { return }
            self.timer = nil
            self.model.refreshNow()
        }
    }

    /// Raises a change event per family whose address moved.
    private func record(_ answers: [PublicAddressInfo]) {
        for info in answers {
            if let previous = lastAddresses[info.family], previous != info.address {
                events.publish(.publicAddressChanged(info.family, info.address))
            }
            lastAddresses[info.family] = info.address
        }
    }

    private func setCountry(_ code: String?) {
        guard code != countryCode else { return }
        let presenceChanged = (code == nil) != (countryCode == nil)
        countryCode = code
        if presenceChanged { onCountryPresenceChange?() }
    }

    private func cancelTimers() {
        timer?.cancel()
        timer = nil
        pendingChange?.cancel()
        pendingChange = nil
        changedAt = nil
    }
}
