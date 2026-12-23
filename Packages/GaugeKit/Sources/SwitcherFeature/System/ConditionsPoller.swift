import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os

/// Why the switcher leaves the keys to macOS although it is on.
enum StandingAside: CaseIterable, Sendable {
    /// Without Accessibility permission it can't see keys.
    case needsAccessibility
    /// The permission reads as granted, but macOS doesn't let keys be watched. That is so for a
    /// while after Gauge was taken off the list in System Settings, for example.
    case keysRefused
    /// A password field, or an app that protects typing like one, keeps keys from every other app.
    case secureInput
    /// A game has taken over a display.
    case game

    /// Whether nothing of the switcher can work meanwhile, not even following other apps.
    var stopsEverything: Bool { self == .needsAccessibility || self == .keysRefused }
}

/// What decides whether the switcher can work now.
struct Conditions: Equatable, Sendable {
    var isTrusted = true
    /// False when macOS has stopped the watching of keys and it can't be started again.
    var canWatchKeys = true
    var hasSecureInput = false
    /// The surfaces of the app in front that cover a display from above the ordinary level.
    var covering: Set<CGWindowID> = []

    /// Why to stand aside, if at all. A covering surface is a game's unless `isOrdinary` says that
    /// its app describes it as a window like any other.
    func reason(isOrdinary: (CGWindowID) -> Bool) -> StandingAside? {
        if !isTrusted { return .needsAccessibility }
        if !canWatchKeys { return .keysRefused }
        if hasSecureInput { return .secureInput }
        return covering.contains { !isOrdinary($0) } ? .game : nil
    }

    /// The level of things being dragged, `CGWindowLevelForKey(.draggingWindow)`.
    private static let dragging = 500

    /// Those of `surfaces` with which app `front` covers one of `displays`.
    static func covering(_ surfaces: [Surface], front: pid_t?, displays: [CGRect]) -> Set<CGWindowID> {
        Set(
            surfaces.filter { surface in
                surface.pid == front && surface.level > 0 && surface.level != dragging
                    && surface.isOnScreen && surface.opacity >= 1
                    && displays.contains { surface.frame.contains($0) }
            }
            .map(\.id))
    }
}

/// Looks at the conditions again and again, since macOS announces none of their changes.
///
/// It works off the main thread and tells it only of changes, so it goes unnoticed: the two
/// questions asked each time take a microsecond together.
final class ConditionsPoller: @unchecked Sendable {
    /// How often. Someone who moves to a password field and presses ⌘Tab needs longer than this
    /// between the two.
    static let interval: DispatchTimeInterval = .milliseconds(250)
    /// How much later macOS may do it, to combine it with other work.
    static let leeway: DispatchTimeInterval = .milliseconds(50)
    /// Reading the surfaces on screen takes half a millisecond, so a game is looked for only every
    /// so many times, which is every 2 s, and whenever another app comes forward.
    static let roundsPerGame = 8

    private let queue = DispatchQueue(label: "io.github.gauge.switcher.conditions", qos: .userInitiated)
    private let checkKeys: @Sendable () -> Bool
    private let onChange: @Sendable (Conditions) -> Void
    // Only used on the queue.
    private var timer: (any DispatchSourceTimer)?
    private var last: Conditions?
    private var front: pid_t?
    private var round = 0

    /// `onChange` gets the conditions when they changed since it was last called. `checkKeys` is
    /// called each time, to start the watching of keys again if macOS stopped it; it returns false
    /// when that is in vain. Both are called on a queue of its own.
    init(checkKeys: @escaping @Sendable () -> Bool, onChange: @escaping @Sendable (Conditions) -> Void) {
        self.checkKeys = checkKeys
        self.onChange = onChange
    }

    /// Starts looking, with `front` as the app in front.
    func start(front: pid_t?) {
        queue.async { [self] in
            guard timer == nil else { return }
            self.front = front
            last = nil
            round = 0
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: Self.leeway)
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
        }
    }

    /// Another app came to the front, or another Space to a display.
    func frontChanged(to front: pid_t?) {
        queue.async { [self] in
            guard timer != nil else { return }
            self.front = front
            round = 0
            look()
        }
    }

    private func look() {
        let covering = round % Self.roundsPerGame == 0 ? Self.covering(front) : last?.covering ?? []
        round += 1
        var conditions = Self.now(covering: covering)
        // The permission alone doesn't tell: it can read as granted when no key arrives any more.
        conditions.canWatchKeys = checkKeys()
        guard conditions != last else { return }
        last = conditions
        onChange(conditions)
    }

    /// The conditions at this moment.
    static func now(front: pid_t?) -> Conditions { now(covering: covering(front)) }

    private static func now(covering: Set<CGWindowID>) -> Conditions {
        Conditions(isTrusted: AXIsProcessTrusted(), hasSecureInput: IsSecureEventInputEnabled(), covering: covering)
    }

    private static func covering(_ front: pid_t?) -> Set<CGWindowID> {
        // Gauge covers a display by itself in some features; those aren't games.
        guard let front, front != getpid() else { return [] }
        return Conditions.covering(SurfaceList.onScreen(), front: front, displays: SurfaceList.displays())
    }
}
