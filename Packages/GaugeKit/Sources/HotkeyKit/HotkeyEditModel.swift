import Observation

/// The shortcut of one hotkey name while it is edited in Settings, by one of two views:
///
/// - ``ShortcutRow`` saves with ``recordAndSave(_:)`` as soon as a shortcut is recorded, as
///   often as the user records one.
/// - The Edit Hotkey sheet keeps what ``HotkeyRecorder`` recorded as a draft until ``save()``;
///   ``cancel()`` leaves the hotkey as it was. Either ends the sheet.
@MainActor
@Observable
public final class HotkeyEditModel: Identifiable {
    /// The hotkey name being edited, for example "dropdown.cpu".
    public let name: String
    /// The hotkey as recorded so far; nil for none.
    public private(set) var draft: Hotkey?
    /// Whether the sheet ended (saved or cancelled); later saves and cancels do nothing.
    public private(set) var isFinished = false
    /// Why ``recordAndSave(_:)`` didn't save the last shortcut: another name uses it. Nil when
    /// it was saved.
    public private(set) var refusal: String?

    private var saved: Hotkey?
    @ObservationIgnored private let otherNames: [String]
    @ObservationIgnored private let store: any HotkeyStoring
    @ObservationIgnored private let onFinish: @MainActor () -> Void
    @ObservationIgnored private let refusalText: @MainActor (_ hotkey: Hotkey, _ owner: String) -> String

    /// Starts from the saved hotkey of `name`.
    ///
    /// - Parameters:
    ///   - name: The hotkey name to edit.
    ///   - otherNames: The names a recorded hotkey must not duplicate (`name` itself is skipped).
    ///   - store: Where the hotkeys are kept.
    ///   - onFinish: Runs after each ``recordAndSave(_:)`` that saved, and once when the sheet
    ///     ends, so the caller can refresh its list.
    ///   - refusalText: Says to the user that `hotkey` is already used by the name `owner`.
    ///     Only the caller knows what its names are called; without it the raw name is shown.
    public init(
        name: String, otherNames: [String], store: any HotkeyStoring,
        onFinish: @escaping @MainActor () -> Void = {},
        refusalText: @escaping @MainActor (_ hotkey: Hotkey, _ owner: String) -> String = {
            "\($0.displayText): \($1)"
        }
    ) {
        self.name = name
        self.otherNames = otherNames
        self.store = store
        self.onFinish = onFinish
        self.refusalText = refusalText
        self.saved = store.hotkey(named: name)
        self.draft = saved
    }

    /// Whether the draft differs from the saved hotkey.
    public var hasChanges: Bool { draft != saved }

    /// The other name that already uses the draft hotkey, if any.
    public var conflictingName: String? { draft.flatMap(owner) }

    /// Whether Save may be clicked: the draft isn't another name's hotkey.
    public var canSave: Bool { conflictingName == nil }

    /// Takes what the recorder recorded (nil when it was cleared there).
    public func record(_ hotkey: Hotkey?) {
        draft = hotkey
    }

    /// Clears the draft (and so the recorder).
    public func clear() {
        draft = nil
    }

    /// Takes what the recorder recorded (nil when it was cleared there) and saves it at once.
    ///
    /// One that another name uses is refused: ``refusal`` says so and ``draft`` stays the hotkey
    /// in use, so the recorder goes back to it.
    public func recordAndSave(_ hotkey: Hotkey?) {
        // Cleared first, so refusing the same shortcut twice is a change each time and the
        // recorder, which still shows it, is drawn again.
        refusal = nil
        if let hotkey, let owner = owner(of: hotkey) {
            refusal = refusalText(hotkey, owner)
            return
        }
        draft = hotkey
        guard hasChanges else { return }
        saveDraft()
        onFinish()
    }

    /// Saves the draft as the hotkey of ``name`` and ends the sheet. Does nothing while the
    /// draft is a duplicate.
    public func save() {
        guard canSave, !isFinished else { return }
        saveDraft()
        finish()
    }

    /// Leaves the saved hotkey as it was. Safe to call again once the sheet ended, for
    /// example when it disappears after Save.
    public func cancel() {
        guard !isFinished else { return }
        finish()
    }

    private func owner(of hotkey: Hotkey) -> String? {
        Hotkey.owner(of: hotkey, among: otherNames, except: name) { [store] in store.hotkey(named: $0) }
    }

    private func saveDraft() {
        store.setHotkey(draft, named: name)
        saved = draft
    }

    private func finish() {
        isFinished = true
        onFinish()
    }
}
