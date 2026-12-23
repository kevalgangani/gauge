import Foundation

/// The apps the mixer treats specially, by how their bundle ids start: helpers and later versions
/// add to the end ("com.steinberg.cubase12", "com.hnc.DiscordCanary").
///
/// A music app belongs here when somebody plays through it live and hears themselves come back:
/// recording programs, instruments and amps, DJ decks, show control. It opens its audio interface
/// itself with the smallest buffer it can, and Gauge's route would add delay between the hand and
/// the ear. Editors and players (Audacity, Music) are left out: a little delay does no harm there,
/// and changing their volume is useful.
///
/// Every id was confirmed in December 2026 where the comments say. An app whose id only a third
/// party gave, such as Reason, isn't listed.
enum AppAudioCatalog {
    static func kind(id: String, name: String) -> AppAudioKind {
        let id = id.lowercased()
        func matches(_ prefixes: [String]) -> Bool { prefixes.contains { id.hasPrefix($0) } }
        if matches(zoom) || isZoomName(name) || musicApps.contains(where: matches) { return .ownAudio }
        return matches(callApps) ? .callApp : .normal
    }

    /// From an installed copy (7.x): the app and its helpers are "us.zoom.…", except ZoomAgent,
    /// which is "zoom.us.ZoomAgent".
    private static let zoom = ["us.zoom.", "zoom.us."]

    /// Whether `name` starts with the word Zoom: "zoom.us", as the installed app is named, "Zoom
    /// Workplace", as Zoom calls it, and "Zoom Rooms". A helper may have no Zoom id to go by.
    private static func isZoomName(_ name: String) -> Bool {
        let name = name.lowercased()
        return name == "zoom" || name.hasPrefix("zoom.") || name.hasPrefix("zoom ")
    }

    /// From installed copies and Homebrew's casks, which add Discord's test versions and the
    /// older Teams.
    private static let callApps = ["com.hnc.discord", "com.microsoft.teams"]

    private static let musicApps = [
        // Apple, and others on the Mac App Store, from its lookup service (itunes.apple.com).
        [
            "com.apple.logic", "com.apple.garageband", "com.apple.mainstage",
            "com.ntrack.ntrack",  // n-Track Studio
            "com.algoriddim.djay",
        ],
        // The makers' own pages: support articles that name the preferences file, or crash
        // reports on their forums, which start with the app's id.
        [
            "com.avid.protools",
            "com.steinberg.cubase", "com.steinberg.nuendo",
            "com.presonus.studioone",
            "com.motu.digitalperformer",
            "com.uaudio.luna",
            "com.native-instruments.",  // Maschine, Traktor, Kontakt and the rest
            "com.serato.",
        ],
        // Homebrew's casks, which quit an app by its id or remove its preferences file.
        [
            "com.ableton.live", "com.bitwig.studio", "com.cockos.reaper", "com.image-line.flstudio", "io.lmms",
            // Instruments, amps and playing together over the network.
            "com.cycling74.max", "com.positivegrid.biasfx", "com.ryanchallinor.bespokesynth",
            "com.sonosaurus.sonobus", "com.vcvrack.rack", "info.puredata.pd", "net.sonic-pi.",
            "net.sourceforge.supercollider", "org.puredata.pd",
            // DJ decks and show control.
            "com.atomixproductions.virtualdj", "com.figure53.qlab", "com.guillemot.djuced", "com.pioneer.rekordbox",
            "org.mixxx.mixxx",
        ],
    ]
}
