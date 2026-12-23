import Foundation
import SystemKit

/// What the user set for one app in the mixer, saved by the app's bundle id.
struct AppAudioSetting: Codable, Equatable, Sendable {
    /// 0 (silent) to 2 (twice as loud); 1 is unchanged.
    var volume: Double = 1
    /// Whether the app is muted here.
    var isMuted = false
    /// The output's uid, or nil to follow the default output.
    var outputUID: String?

    /// The setting of an app never changed.
    static let standard = AppAudioSetting()

    init(volume: Double = 1, isMuted: Bool = false, outputUID: String? = nil) {
        self.volume = volume
        self.isMuted = isMuted
        self.outputUID = outputUID
    }

    /// Reads a saved setting; a missing field takes its default, so a save from another
    /// version still reads.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        volume = try container.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        outputUID = try container.decodeIfPresent(String.self, forKey: .outputUID)
    }
}

/// How the mixer treats an app.
enum AppAudioKind: Equatable, Sendable {
    /// Its volume and output can be changed.
    case normal
    /// It manages its own audio, so Gauge never touches it.
    case ownAudio
    /// A call app: left alone unless the user allows volume control for it.
    case callApp
}

/// The mixer's decisions, with no audio and no system calls.
enum AppAudioRules {
    /// The loudest an app can be set to: twice as loud, limited so it doesn't clip.
    static let maximumVolume = 2.0

    /// Whether `setting` needs the app's audio routed through Gauge: only then is it tapped,
    /// so apps the user never touched play exactly as before.
    static func needsRoute(_ setting: AppAudioSetting) -> Bool {
        setting.isMuted || !AudioVolumeCurve.isUnity(setting.volume) || setting.outputUID != nil
    }

    /// Whether `setting` changes only the volume, so its route can be released while the app is
    /// quiet: a muted app, or one sent to another output, would sound wrong for a moment before
    /// its route is built again.
    static func restsWhileQuiet(_ setting: AppAudioSetting) -> Bool {
        !setting.isMuted && setting.outputUID == nil
    }

    /// The gain to apply: 0 when muted, else the volume on the mixer's curve (the slider position
    /// squared, so 50% is −12 dB and 200% is +12 dB).
    static func gain(_ setting: AppAudioSetting) -> Float {
        setting.isMuted ? 0 : AudioVolumeCurve.gain(position: setting.volume)
    }

    /// The output to play through: the chosen one while it is connected, else the default.
    static func output(for setting: AppAudioSetting, connected: Set<String>, defaultUID: String?) -> String? {
        if let chosen = setting.outputUID, connected.contains(chosen) { return chosen }
        return defaultUID
    }

    /// `volume` as a whole percent, past 100% too: "140%".
    ///
    /// It reads 100% only at exactly normal level: a hair under shows 99%, a hair over 101%, so
    /// "100%" never hides a change.
    static func percentText(_ volume: Double, locale: Locale = .autoupdatingCurrent) -> String {
        var clamped = min(max(volume.isFinite ? volume : 0, 0), maximumVolume)
        if (clamped * 100).rounded() == 100, clamped != 1 {
            clamped = clamped < 1 ? 0.99 : 1.01
        }
        return clamped.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// How the mixer treats the app with bundle id `id` and name `name`.
    static func kind(id: String, name: String) -> AppAudioKind {
        AppAudioCatalog.kind(id: id, name: name)
    }

    /// Whether `volume` is a boost past 100%.
    static func isBoosted(_ volume: Double) -> Bool { volume > 1.005 }

    /// The order the mixer lists apps in: pinned apps first, then the rest. Within each, the
    /// order the user dragged them into, then apps never arranged by name (and id, so equal
    /// names don't swap places between refreshes).
    static func ordered<App>(
        _ apps: [App], id: (App) -> String, name: (App) -> String, pinned: Set<String>, arrangement: [String]
    ) -> [App] {
        let rank = Dictionary(arrangement.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return apps.sorted { lhs, rhs in
            let (left, right) = (id(lhs), id(rhs))
            if pinned.contains(left) != pinned.contains(right) { return pinned.contains(left) }
            switch (rank[left], rank[right]) {
            case (let first?, let second?): return first < second
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil):
                let order = name(lhs).localizedStandardCompare(name(rhs))
                return order == .orderedSame ? left < right : order == .orderedAscending
            }
        }
    }

    /// The saved arrangement after the user moved `moved` among the rows `visible` (one group,
    /// in its order on screen) to `index`. Apps not on screen keep their places; rows never
    /// arranged join at the end.
    static func arrangement(
        _ arrangement: [String], moving moved: String, to index: Int, among visible: [String]
    ) -> [String] {
        var reordered = visible.filter { $0 != moved }
        reordered.insert(moved, at: min(max(index, 0), reordered.count))
        let visibleSet = Set(visible)
        var queue = reordered[...]
        var result: [String] = []
        for id in arrangement {
            if visibleSet.contains(id) {
                if let next = queue.popFirst() { result.append(next) }
            } else {
                result.append(id)
            }
        }
        result.append(contentsOf: queue)
        return result
    }

    /// The id the mixer files sound under that no app owns (system sounds, the Simulator).
    static let otherAudioID = "io.github.gauge.otherAudio"
}
