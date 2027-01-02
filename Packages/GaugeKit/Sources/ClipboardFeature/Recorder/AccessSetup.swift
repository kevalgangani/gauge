import Foundation
import Observation

/// Leads the user through what macOS wants before Gauge may read what is copied.
@MainActor
@Observable
final class AccessSetup {
    /// What the sheet says.
    enum Step: Equatable {
        /// Why Gauge needs it, and that macOS will ask.
        case explaining
        /// macOS didn't ask. It will at the next copy.
        case waiting
        /// Which switch to set in System Settings.
        case allowing
        /// That it works now.
        case done
        /// That macOS allows it, but the history can't be written.
        case cannotSave
    }

    /// How long the sheet says that it works before it closes by itself.
    private static let readingTime: Duration = .seconds(3)

    /// It stays as it is when the sheet closes, as that takes a moment.
    private(set) var step = Step.explaining
    private(set) var isOpen = false
    @ObservationIgnored private let recorder: Recorder

    init(recorder: Recorder) { self.recorder = recorder }

    /// Opens the sheet if access is missing.
    func open() {
        // Paused, it says so only from now on.
        recorder.isLedToAccess = true
        guard case .needsAccess = recorder.status else {
            recorder.isLedToAccess = false
            return
        }
        isOpen = true
        follow()
    }

    /// Closes the sheet. What it asked macOS for and didn't get yet is no longer wanted.
    func close() {
        isOpen = false
        recorder.withdraw()
        recorder.isLedToAccess = false
    }

    /// Has macOS ask.
    func proceed() {
        recorder.askOnce()
        follow()
    }

    func openSystemSettings() { recorder.mac.openPasteboardSettings() }

    /// Turns to the step for the recorder's status. Called at each change of that.
    func follow() {
        guard isOpen else { return }
        switch recorder.status {
        case .needsAccess(.notAsked): step = recorder.hasAsked ? .waiting : .explaining
        case .needsAccess: step = .allowing
        case .saving: finish()
        case .cannotSave: step = .cannotSave
        // What it says would no longer be so. Paused, it has nothing more to say once macOS allows it.
        case .off, .paused: close()
        }
    }

    private func finish() {
        guard step != .done else { return }
        step = .done
        Task {
            await recorder.mac.sleep(Self.readingTime)
            if step == .done { close() }
        }
    }
}
