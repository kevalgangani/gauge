import Foundation

/// Which files are gone.
extension PanelModel {
    /// Looks for the files of `clips`, once at each opening and after they were copied again. A disk that doesn't
    /// answer keeps only the rest of `clips` waiting, and a file that is still looked for isn't looked for twice.
    func lookForFiles(of clips: [Clip]) {
        let unknown = clips.filter { clip in
            guard clip.kind == .files, lookedFor[clip.id] != clip.date else { return false }
            lookedFor[clip.id] = clip.date
            return beingLookedFor[clip.id] != clip.date
        }
        guard !unknown.isEmpty else { return }
        Task { [weak self, store, findFiles, opening] in
            for clip in unknown {
                guard self?.isOpen == true, self?.opening == opening else { return }
                self?.beingLookedFor[clip.id] = clip.date
                let content = try? await store.content(clip.id)
                let isGone = if let content { await findFiles(content).isEmpty } else { false }
                self?.found(clip, isGone: isGone)
            }
        }
    }

    /// What was found counts for a later opening too, unless the item was copied again since.
    private func found(_ clip: Clip, isGone: Bool) {
        if beingLookedFor[clip.id] == clip.date { beingLookedFor[clip.id] = nil }
        if isOpen, lookedFor[clip.id] == clip.date { setMissing(clip.id, isGone) }
    }
}

extension Copied {
    /// Its files that are still there. A slow disk can take its time, so a thread is used that nobody else waits for.
    func foundFiles() async -> [URL] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: ClipJoiner.urls(of: self))
            }
        }
    }
}
