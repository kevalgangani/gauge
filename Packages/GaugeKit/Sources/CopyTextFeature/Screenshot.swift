import AppKit

extension NSPasteboard.PasteboardType {
    /// Says which app something was copied in, by its bundle id, to those that keep what is copied.
    static let source = Self("org.nspasteboard.source")
}

/// What a screenshot from the menu shows.
enum Screenshot: Equatable {
    /// An area the user draws.
    case area
    /// A window the user clicks.
    case window
    /// The whole display with the pointer.
    case screen

    /// What tells macOS's `screencapture` to take it.
    @MainActor var arguments: [String] {
        switch self {
        case .area: ["-i"]
        case .window: ["-i", "-w"]
        case .screen: Self.arguments(forDisplay: Self.displayWithPointer())
        }
    }

    /// Takes the display with `bounds`, in the coordinates of all displays.
    static func arguments(forDisplay bounds: CGRect) -> [String] {
        let numbers = [bounds.minX, bounds.minY, bounds.width, bounds.height]
        return ["-R" + numbers.map { String(Int($0)) }.joined(separator: ",")]
    }

    private static func displayWithPointer() -> CGRect {
        var display = CGMainDisplayID()
        var count: UInt32 = 0
        if let pointer = CGEvent(source: nil)?.location { CGGetDisplaysWithPoint(pointer, 1, &display, &count) }
        return CGDisplayBounds(count > 0 ? display : CGMainDisplayID())
    }

    /// A picture of it, or nil when the user cancelled. Whoever gets it deletes it with
    /// ``ScreenArea/discard(_:)``.
    @MainActor func take() async -> URL? {
        // The menu it was chosen in is still fading, and would be in the picture.
        if self == .screen { try? await Task.sleep(for: .milliseconds(300)) }
        return await ScreenArea.picture(arguments)
    }

    /// Puts the picture in `file` on the clipboard, and beside it the bundle id of the app it is from. Says
    /// whether it could.
    @MainActor static func copy(
        _ file: URL, to pasteboard: NSPasteboard = .general, from source: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        guard let picture = try? Data(contentsOf: file), !picture.isEmpty else { return false }
        pasteboard.clearContents()
        guard pasteboard.setData(picture, forType: .png) else { return false }
        if let source { pasteboard.setString(source, forType: .source) }
        return true
    }
}
