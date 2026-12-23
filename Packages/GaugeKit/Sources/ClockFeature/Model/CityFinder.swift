import Foundation
import Observation

/// What makes a new ``CitySearch`` for a language and a moment, in steps.
typealias CityLoad = @Sendable (Locale, Date) -> AsyncStream<CitySearch>

/// Where the city the search finds goes.
enum CityTarget: Equatable {
    /// In the place of the city with this zone.
    case replacing(String)
    /// After the last city.
    case end
}

/// What the city search keeps while it is used: where its pick goes, the query, what it found and
/// the result the arrow keys stand on.
@MainActor
@Observable
final class CityFinder {
    /// The latest step of the search; `nil` until the first is read.
    var search: CitySearch? {
        didSet { update() }
    }
    var query = "" {
        didSet {
            selectedID = nil
            update()
        }
    }
    /// The zones already in the list.
    var added: [String] = [] {
        didSet { update() }
    }
    private(set) var results: [CitySearchResult] = []
    /// The result the user went to; `nil` for the first.
    var selectedID: String?
    /// Where the pick goes; `nil` while the search is closed.
    private(set) var target: CityTarget?
    /// Counts the moves of the keyboard: only those scroll the list, or it would jump back to
    /// where the pointer rests.
    private(set) var keyboardMoves = 0
    /// Where the pointer was last seen over the list, on screen.
    @ObservationIgnored private var pointer: CGPoint?

    /// What Return picks. A city already listed is passed over.
    var selected: CitySearchResult? {
        let open = results.filter { !$0.isAdded }
        return open.first { $0.id == selectedID } ?? open.first
    }

    /// Whether to say that there is no such city, which only the whole search can know.
    var saysNothingFound: Bool {
        search?.isComplete == true && !SearchableName.folded(query).isEmpty && results.isEmpty
    }

    /// Whether there is nothing to show because not everything is read yet.
    var isStillLoading: Bool { results.isEmpty && search?.isComplete != true }

    /// Goes `step` results down, or up when negative, and stays in the list. The result gone to,
    /// if that is another.
    @discardableResult
    func move(by step: Int) -> CitySearchResult? {
        let open = results.filter { !$0.isAdded }
        guard let before = selected, let index = open.firstIndex(where: { $0.id == before.id }) else { return nil }
        let result = open[min(max(index + step, 0), open.count - 1)]
        guard result.id != before.id else { return nil }
        selectedID = result.id
        keyboardMoves += 1
        return result
    }

    /// Chooses the result under the pointer, if the pointer is what moved: a list scrolled under a
    /// resting pointer must not take the choice from the arrow keys.
    ///
    /// - Parameter location: Where the pointer is on screen.
    func hover(_ result: CitySearchResult, at location: CGPoint) {
        defer { pointer = location }
        guard let pointer, pointer != location, !result.isAdded else { return }
        selectedID = result.id
    }

    /// Opens the search with an empty field, for a city that goes to `target`; `added` are the
    /// zones already listed.
    func open(_ target: CityTarget, added: [String]) {
        self.added = added
        query = ""
        pointer = nil
        self.target = target
    }

    func close() {
        target = nil
    }

    /// Puts the city of `zone` where the search was opened for, and closes it.
    func pick(_ zone: String, into preferences: ClockPreferences) {
        switch target {
        case .replacing(let old): preferences.replace(city: old, with: zone)
        case .end: preferences.add(city: zone)
        case nil: break
        }
        close()
    }

    /// Reads the search, until the task that calls this is cancelled.
    func load(with load: CityLoad, locale: Locale, now: Date) async {
        for await step in load(locale, now) { search = step }
    }

    private func update() {
        results = search?.results(for: query, added: added) ?? []
    }
}
