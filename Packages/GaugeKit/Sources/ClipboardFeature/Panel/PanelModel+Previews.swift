import Foundation

/// What the list makes of a change in the store.
extension PanelModel {
    /// Reads the list again, unless only previews changed. Those go on their cards, and the same cards stay where they
    /// are: a title is searched too, and one that arrives late would otherwise add a card or take one away, just as
    /// the user presses Return or ⌘1.
    func follow(_ change: ClipChange) async {
        guard case .previews(let ids) = change, problem != .loading else { return await load() }
        let opening = opening
        // What is being read may be from before.
        await loaded()
        let listed = clips.map(\.id).filter(ids.contains)
        guard !listed.isEmpty else { return }
        do {
            let found = try await store.clips(listed)
            if isOpen, opening == self.opening { showPreviews(of: found) }
        } catch {
            log(error)
        }
    }

    /// Puts the previews of `found` on their cards.
    private func showPreviews(of found: [Clip]) {
        let previews = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.preview) })
        var all = clips
        for (place, clip) in clips.enumerated() where !isHidden(clip) {
            if let new = previews[clip.id], new != clip.preview { all[place].preview = new }
        }
        if all != clips { clips = all }
    }

    /// Whether `clip` is hidden now. Then it has nothing of its content.
    func isHidden(_ clip: Clip) -> Bool { clip.isSecret && !revealed.contains(clip.id) }

    func presentable(_ clip: Clip) -> Clip { isHidden(clip) ? clip.withoutContent : clip }
}
