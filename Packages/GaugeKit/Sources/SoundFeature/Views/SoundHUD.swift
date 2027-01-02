import GaugeUI

/// Shows a notice of Mic Mute.
@MainActor
final class SoundHUD {
    private let panel = NoticePanel()

    /// Shows `notice`, replacing any that shows.
    func show(_ notice: MicMuteNotice) {
        panel.show(MicMuteNoticeView(notice: notice), for: notice.duration, saying: notice.spoken)
    }
}
