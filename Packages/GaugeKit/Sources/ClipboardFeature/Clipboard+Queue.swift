import SwiftUI

/// The queue, and what joins it.
extension Clipboard {
    /// Whether the box with the queue is open. What is copied joins the queue only then. Closed, the queue stays as it
    /// is.
    var isQueueOpen: Bool {
        get { queue?.isOpen == true }
        set { queue?.isOpen = newValue && settings.isEnabled }
    }

    /// Lets `panel` and the queue work together, and its button for that.
    func connect(_ panel: ClipPanelController) {
        connect(panel.model)
        panel.isQueueOpen = Binding { [weak self] in
            self?.isQueueOpen == true
        } set: { [weak self] in
            self?.isQueueOpen = $0
        }
        panel.queued = { [weak queue] in queue?.entries.count ?? 0 }
        panel.quickLookWindow.queuePlace = { [weak queueBox] in queueBox?.longest }
        queueBox?.onMove = { [weak panel] in panel?.quickLookWindow.queueMoved() }
        panel.model.readImage = { [weak imageText] in await imageText?.readNow($0) }
    }

    /// Lets `panel` and the queue work together. `panel` has to have been made with ``paster``.
    func connect(_ panel: PanelModel) {
        panel.addToQueue = { [weak self] clips in
            guard let self, settings.isEnabled else { return }
            queue?.add(clips)
            isQueueOpen = true
        }
        // The recorder passes over what Gauge itself copied.
        panel.onCopy = { [weak queue] in queue?.collect($0) }
        queue?.panelOpening = { [weak panel] in panel.flatMap { $0.isOpen ? $0.opening : nil } }
        queue?.closePanel = { [weak panel] in
            guard let panel, panel.isOpen else { return }
            panel.closePanel()
            panel.didClose()
        }
    }

    /// Gets each item that was saved. All that do something with it are called here, and their order doesn't matter.
    func wasSaved(_ clip: Clip) {
        queue?.collect([clip])
        if clip.kind == .image { imageText?.apply() }
        links?.load(clip)
    }
}
