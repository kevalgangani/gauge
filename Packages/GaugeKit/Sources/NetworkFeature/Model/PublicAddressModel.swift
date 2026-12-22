import Foundation
import GaugeCore
import Observation
import SystemKit
import os

/// What identifies the network the Mac is on: the primary interface and every routable address.
///
/// The public address is looked up again only when this changes. The primary interface is
/// read only while the dropdown is open, so an unknown one on either side isn't a change.
struct NetworkIdentity: Equatable {
    private static let linkLocalIPv6Prefix = "fe80:"

    /// The BSD name of the primary interface, when it was read.
    let primary: String?
    /// The addresses of every interface that isn't loopback, without IPv6 link-local ones.
    let addresses: Set<String>

    init(primary: String?, addresses: Set<String>) {
        self.primary = primary
        self.addresses = addresses
    }

    /// The identity of the network in `snapshot`.
    init(_ snapshot: NetworkSnapshot) {
        let addresses = snapshot.interfaces.filter { !$0.isLoopback }.flatMap { $0.ipv4 + $0.ipv6 }
        self.init(
            primary: snapshot.primaryInterface,
            addresses: Set(addresses.filter { !$0.lowercased().hasPrefix(Self.linkLocalIPv6Prefix) }))
    }

    /// Whether `other` is a different network.
    func differs(from other: NetworkIdentity) -> Bool {
        guard addresses == other.addresses else { return true }
        guard let primary, let otherPrimary = other.primary else { return false }
        return primary != otherPrimary
    }

    /// `other`, keeping this primary interface when `other` doesn't know it.
    func updated(with other: NetworkIdentity) -> NetworkIdentity {
        NetworkIdentity(primary: other.primary ?? primary, addresses: other.addresses)
    }
}

/// The public IPv4 and IPv6 lookups, cached per network.
///
/// The monitor calls ``open(network:)`` when the dropdown opens with the setting on, and
/// ``observe(network:isOpen:)`` on every snapshot. A family is asked once per network: on
/// the first open, and again after a network change. A failure is cached too and retried
/// on an open only once ``failureCooldown`` has passed. While the feature runs with the
/// setting on, ``PublicAddressRefresher`` also calls ``refreshNow()`` on a timer and after
/// network changes, dropdown open or not.
@MainActor
@Observable
final class PublicAddressModel {
    /// How long a failed family is shown as "—" before an open may ask again.
    static let failureCooldown: Duration = .seconds(600)
    /// The shortest time between two manual refreshes.
    static let manualRefreshInterval: Duration = .seconds(3)

    /// The IPv4 lookup.
    private(set) var ipv4: PublicLookup = .idle
    /// The IPv6 lookup.
    private(set) var ipv6: PublicLookup = .idle

    /// When a lookup last succeeded, for the tile's "From … · 2 min ago" line.
    private(set) var updatedAt: Date?

    /// What the tile shows.
    var section: PublicAddressSection { PublicAddressSection(ipv4: ipv4, ipv6: ipv6) }

    /// When the latest lookup started, for debouncing network changes.
    @ObservationIgnored private(set) var lastStartedAt: ContinuousClock.Instant?
    /// Called each time no lookup is left in flight, with both families answered or failed.
    @ObservationIgnored var onLookupsFinished: (@MainActor () -> Void)?
    /// Called when the network changed and the answers for the old one were dropped, along with
    /// any lookup in flight, which then never reports finishing.
    @ObservationIgnored var onNetworkChange: (@MainActor () -> Void)?
    /// Whether a lookup is in flight.
    var isLookingUp: Bool { !tasks.isEmpty }

    @ObservationIgnored private var provider: any PublicAddressProviding
    @ObservationIgnored private let now: @MainActor () -> ContinuousClock.Instant
    @ObservationIgnored private let date: @MainActor () -> Date
    /// When each family last failed, for the cooldown.
    @ObservationIgnored private var failedAt: [IPFamily: ContinuousClock.Instant] = [:]
    /// When the user last asked for a refresh, for ``manualRefreshInterval``.
    @ObservationIgnored private var lastManualRefresh: ContinuousClock.Instant?
    @ObservationIgnored private var network: NetworkIdentity?
    @ObservationIgnored private var tasks: [IPFamily: Task<Void, Never>] = [:]
    /// Bumped whenever results in flight must be dropped (close, network change, reset).
    @ObservationIgnored private var generation = 0
    /// One log per family, so a failure is logged once, not on every attempt.
    @ObservationIgnored private let failureLogs: [IPFamily: FailureTransitionLog] = [
        .ipv4: FailureTransitionLog(category: "network", subject: "Public IPv4 address"),
        .ipv6: FailureTransitionLog(category: "network", subject: "Public IPv6 address"),
    ]
    @ObservationIgnored private let logger = Log.logger(category: "network")

    /// Creates the model; tests inject `now` to move past the cooldown, and `date` for
    /// ``updatedAt``.
    init(
        provider: any PublicAddressProviding,
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },
        date: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.provider = provider
        self.now = now
        self.date = date
    }

    /// Asks `provider` from now on, forgetting everything asked of the previous one.
    func use(_ provider: any PublicAddressProviding) {
        reset()
        self.provider = provider
    }

    /// Looks both families up again now, ignoring the cache and the failure cooldown, but
    /// never doubling a lookup in flight. For the refresher's timer and network changes.
    func refreshNow() {
        for family in IPFamily.allCases {
            start(family)
        }
    }

    /// The dropdown opened: forget the cache if the network changed, then look up each
    /// family with no answer yet, or whose failure is older than ``failureCooldown``.
    func open(network current: NetworkIdentity?) {
        if let current { adopt(current) }
        for family in IPFamily.allCases where isDue(family) {
            start(family)
        }
    }

    /// A new snapshot arrived. After a network change the cache is cleared, and refilled
    /// only if the dropdown `isOpen`.
    func observe(network current: NetworkIdentity, isOpen: Bool) {
        guard adopt(current) else { return }
        guard isOpen else { return }
        for family in IPFamily.allCases { start(family) }
    }

    /// The user asked to look both families up again: ignores the cache and the failure
    /// cooldown, but not ``manualRefreshInterval``, and never doubles a lookup in flight.
    func refresh() {
        let current = now()
        if let last = lastManualRefresh, current - last < Self.manualRefreshInterval { return }
        lastManualRefresh = current
        for family in IPFamily.allCases {
            start(family)
        }
    }

    /// The dropdown closed. A lookup in flight is left to finish, so its answer is cached
    /// instead of being asked for again on the next open.
    func close() {}

    /// Forgets everything, for when the setting is turned off.
    func reset() {
        cancelInFlight()
        network = nil
        forgetResults()
        updatedAt = nil
        lastStartedAt = nil
    }

    /// Records `current`, clearing the cache when it is a different network.
    /// - Returns: Whether the network changed.
    @discardableResult private func adopt(_ current: NetworkIdentity) -> Bool {
        guard let known = network else {
            network = current
            return false
        }
        network = known.updated(with: current)
        guard known.differs(from: current) else { return false }
        logger.info("Network changed; forgetting the public addresses")
        cancelInFlight()
        forgetResults()
        // A dropped lookup doesn't count as one made since the change.
        lastStartedAt = nil
        onNetworkChange?()
        return true
    }

    private func forgetResults() {
        ipv4 = .idle
        ipv6 = .idle
        failedAt = [:]
    }

    /// Whether an open should ask for `family`.
    private func isDue(_ family: IPFamily) -> Bool {
        switch lookup(family) {
        case .idle: return true
        case .loading, .loaded: return false
        case .failed: return failedAt[family].map { now() - $0 >= Self.failureCooldown } ?? true
        }
    }

    private func cancelInFlight() {
        generation += 1
        for task in tasks.values { task.cancel() }
        tasks = [:]
    }

    private func start(_ family: IPFamily) {
        guard tasks[family] == nil else { return }
        logger.debug("Looking up the public \(String(describing: family), privacy: .public) address")
        lastStartedAt = now()
        set(family, .loading)
        let generation = generation
        tasks[family] = Task { [weak self, provider] in
            let result: Result<PublicAddressInfo, any Error>
            do {
                result = .success(try await provider.lookUp(family))
            } catch {
                result = .failure(error)
            }
            self?.finish(family, result, generation: generation)
        }
    }

    private func finish(_ family: IPFamily, _ result: Result<PublicAddressInfo, any Error>, generation: Int) {
        guard generation == self.generation else { return }
        tasks[family] = nil
        switch result {
        case .success(let info):
            failureLogs[family]?.recordSuccess()
            failedAt[family] = nil
            updatedAt = date()
            set(family, .loaded(info))
        case .failure(let error):
            failureLogs[family]?.recordFailure(error)
            failedAt[family] = now()
            set(family, .failed)
        }
        if tasks.isEmpty { onLookupsFinished?() }
    }

    private func lookup(_ family: IPFamily) -> PublicLookup {
        family == .ipv4 ? ipv4 : ipv6
    }

    private func set(_ family: IPFamily, _ lookup: PublicLookup) {
        switch family {
        case .ipv4: ipv4 = lookup
        case .ipv6: ipv6 = lookup
        }
    }
}
