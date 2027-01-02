import SwiftUI

/// Something that VoiceOver says without the user being there.
public struct Spoken: Equatable, Sendable {
    /// The words.
    public let text: String
    /// Whether it waits until VoiceOver has said what it is saying, for what only informs or has been so for a while.
    /// What came of something the user did interrupts that.
    public let waits: Bool

    /// Both lines of a notice, or only the first.
    public init(_ title: String, _ detail: String? = nil, waits: Bool = false) {
        text = detail.map { title + (title.last?.isPunctuation == true ? " " : ". ") + $0 } ?? title
        self.waits = waits
    }

    /// What macOS gets.
    var announcement: AttributedString {
        var said = AttributedString(text)
        said.accessibilitySpeechAnnouncementPriority = waits ? .low : .default
        return said
    }

    /// Has VoiceOver say it, if that is on.
    @MainActor public func post() { AccessibilityNotification.Announcement(announcement).post() }
}
