import Observation

/// The shortcut of one hotkey name while a ``ShortcutRow`` shows it: saved as soon as one is recorded, as
/// often as the user records one.
@MainActor
@Observable
public final class HotkeyEditModel {
    /// The hotkey name being edited, for example "dropdown.cpu".
    public let name: String
    /// The hotkey in use; nil for none.
    public private(set) var hotkey: Hotkey?
    /// Why ``recordAndSave(_:)`` didn't save the last shortcut: another name uses it. Nil when
    /// it was saved.
    public private(set) var refusal: String?

    @ObservationIgnored private let otherNames: [String]
    @ObservationIgnored private let store: any HotkeyStoring
    @ObservationIgnored private let onSave: @MainActor () -> Void
    @ObservationIgnored private let refusalText: @MainActor (_ hotkey: Hotkey, _ owner: String) -> String

    /// Starts from the saved hotkey of `name`.
    ///
    /// - Parameters:
    ///   - name: The hotkey name to edit.
    ///   - otherNames: The names a recorded hotkey must not duplicate (`name` itself is skipped).
    ///   - store: Where the hotkeys are kept.
    ///   - onSave: Runs after each ``recordAndSave(_:)`` that saved, so the caller can refresh its list.
    ///   - refusalText: Says to the user that `hotkey` is already used by the name `owner`.
    ///     Only the caller knows what its names are called; without it the raw name is shown.
    public init(
        name: String, otherNames: [String], store: any HotkeyStoring,
        onSave: @escaping @MainActor () -> Void = {},
        refusalText: @escaping @MainActor (_ hotkey: Hotkey, _ owner: String) -> String = {
            "\($0.displayText): \($1)"
        }
    ) {
        self.name = name
        self.otherNames = otherNames
        self.store = store
        self.onSave = onSave
        self.refusalText = refusalText
        self.hotkey = store.hotkey(named: name)
    }

    /// Takes what the recorder recorded (nil when it was cleared there) and saves it at once.
    ///
    /// One that another name uses is refused: ``refusal`` says so and ``hotkey`` stays the one in use, so
    /// the recorder goes back to it.
    public func recordAndSave(_ recorded: Hotkey?) {
        // Cleared first, so refusing the same shortcut twice is a change each time and the
        // recorder, which still shows it, is drawn again.
        refusal = nil
        if let recorded, let owner = owner(of: recorded) {
            refusal = refusalText(recorded, owner)
            return
        }
        guard recorded != hotkey else { return }
        hotkey = recorded
        store.setHotkey(recorded, named: name)
        onSave()
    }

    /// Takes the saved hotkey over again, after something else than the recorder saved one. What was said about a
    /// shortcut that was refused before is gone then.
    public func reload() {
        let saved = store.hotkey(named: name)
        if saved != hotkey { hotkey = saved }
        if refusal != nil { refusal = nil }
    }

    private func owner(of hotkey: Hotkey) -> String? {
        Hotkey.owner(of: hotkey, among: otherNames, except: name) { [store] in store.hotkey(named: $0) }
    }
}
