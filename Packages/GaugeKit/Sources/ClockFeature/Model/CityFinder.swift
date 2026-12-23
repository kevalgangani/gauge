import Foundation
import Observation

/// What makes a new ``CitySearch`` for a language and a moment, in steps.
typealias CityLoad = @Sendable (Locale, Date) -> AsyncStream<CitySearch>

/// What the city search keeps while it is used: the query, what it found and the result the
/// arrow keys stand on.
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

    /// What Return picks. A city already listed is passed over.
    var selected: CitySearchResult? {
        let open = results.filter { !$0.isAdded }
        return open.first { $0.id == selectedID } ?? open.first
    }

    /// Whether to say that there is no such city, which only the whole search can know.
    var saysNothingFound: Bool {
        search?.isComplete == true && !SearchableName.folded(query).isEmpty && results.isEmpty
    }

    /// Goes `step` results down, or up when negative, and stays in the list.
    func move(by step: Int) {
        let open = results.filter { !$0.isAdded }
        guard let index = open.firstIndex(where: { $0.id == selected?.id }) else { return }
        selectedID = open[min(max(index + step, 0), open.count - 1)].id
    }

    /// Empties the field for a new search among cities other than `added`.
    func start(added: [String]) {
        self.added = added
        query = ""
    }

    /// Reads the search, until the task that calls this is cancelled.
    func load(with load: CityLoad, locale: Locale, now: Date) async {
        for await step in load(locale, now) { search = step }
    }

    private func update() {
        results = search?.results(for: query, added: added) ?? []
    }
}
