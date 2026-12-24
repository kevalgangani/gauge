import CoreAudio
import Foundation
import IOKit.audio

/// What a Bluetooth output says it is, in the device class it gives when it pairs.
enum BluetoothAudioKind: Sendable, Equatable {
    /// Its class is "Headphones" or "Headset".
    case headphones
    /// Its class is "Speaker".
    case speaker
    /// It gives no class, or one that could be either.
    case unknown
    /// The answer isn't in yet.
    case lookingUp

    /// The kind for `device_minorType` in System Information's Bluetooth report, in English:
    /// `BluetoothReport` puts a translated word back, should macOS ever give one. These three were seen
    /// there for paired headsets, earbuds and speakers.
    init(minorType: String?) {
        switch minorType {
        case "Headphones", "Headset": self = .headphones  // not a text: the report's word.
        case "Speaker": self = .speaker  // not a text: the report's word.
        default: self = .unknown
        }
    }
}

/// What the parts of an audio device say about whether it is headphones: true or false when they
/// say, nil when they don't.
enum HeadphoneSignals {
    /// For a jack's data source, from the port types in IOKit's `IOAudioTypes.h`, which the
    /// built-in output uses (a MacBook's speakers report `ispk`).
    static func fromDataSource(_ source: UInt32) -> Bool? {
        switch Int(source) {
        case kIOAudioOutputPortSubTypeHeadphones: true
        case kIOAudioOutputPortSubTypeInternalSpeaker, kIOAudioOutputPortSubTypeExternalSpeaker,
            kIOAudioOutputPortSubTypeLine, kIOAudioOutputPortSubTypeSPDIF:
            false
        default: nil
        }
    }

    /// For what an output stream connects to. Drivers answer with Core Audio's own types
    /// (`AudioHardwareBase.h`) or with the USB Audio class's (`IOAudioTypes.h`): a MacBook's
    /// speakers report 0x0301, the USB code. A line or digital output can lead anywhere.
    static func fromTerminal(_ type: UInt32) -> Bool? {
        switch type {
        case kAudioStreamTerminalTypeHeadphones:
            return true
        case kAudioStreamTerminalTypeSpeaker, kAudioStreamTerminalTypeLFESpeaker,
            kAudioStreamTerminalTypeReceiverSpeaker, kAudioStreamTerminalTypeHDMI,
            kAudioStreamTerminalTypeDisplayPort:
            return false
        default:
            break
        }
        switch Int(type) {
        case OUTPUT_HEADPHONES, OUTPUT_HEAD_MOUNTED_DISPLAY_AUDIO, BIDIRECTIONAL_HEADSET:
            return true
        case OUTPUT_SPEAKER, OUTPUT_DESKTOP_SPEAKER, OUTPUT_ROOM_SPEAKER, OUTPUT_COMMUNICATION_SPEAKER,
            OUTPUT_LOW_FREQUENCY_EFFECTS_SPEAKER, BIDIRECTIONAL_HANDSET, BIDIRECTIONAL_SPEAKERPHONE_NO_ECHO_REDX,
            BIDIRECTIONAL_ECHO_SUPPRESSING_SPEAKERPHONE, BIDIRECTIONAL_ECHO_CANCELING_SPEAKERPHONE:
            return false
        default:
            return nil
        }
    }

    /// Whether `name` reads like headphones: the last resort, for devices that report nothing.
    static func isInName(_ name: String) -> Bool {
        name.precomposedStringWithCanonicalMapping
            .range(of: namePattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let namePattern =
        "(" + words.joined(separator: "|") + ")|(?<!\\p{L})(" + models.joined(separator: "|") + ")"

    /// Words for headphones, anywhere in a name.
    private static let words =
        [
            // English. "Buds" ends the word, or a number follows: LinkBuds, Galaxy Buds4 Pro.
            "headphone", "headset", "earphone", "earbud", "buds(?!\\p{L})",
        ] + [
            // What macOS calls headphones in its other languages, from the tables of its own audio
            // driver (MacAudio.driver, "External Headphones") and Sound settings ("Headphone
            // port"), cut to the part that stays the same in both.
            // not a text: looked for in names.
            "kopfhörer", "écouteurs", "casque d’écoute", "auricular", "audífono", "cuffie",
            // not a text: looked for in names.
            "fones? de ouvido", "auscultador", "koptelefoon", "hörlur", "hovedtelefon", "hodetelefon",
            "kuulok", "słuchaw", "sluchát", "slúchad", "slušal", "fejhallgató", "căști", "kulaklık",
            // not a text: looked for in names.
            "наушник", "навушник", "ακουστικ", "אוזניות", "سماعات رأس", "سماعة الرأس", "हेडफ़ोन",
            "หูฟัง", "tai nghe", "fon kepala", "헤드폰", "ヘッドフォン", "耳机", "耳機", "耳筒",  // not a text: looked for in names.
        ]

    /// Names of headphones that don't say so, at the start of a word. Each family was checked
    /// against its maker's pages, or Wikipedia for Beats, to have no speakers in it.
    private static let models = [
        // Apple's AirPods and EarPods. Beats, without the Pill speakers.
        // not a text: looked for in names.
        "airpods", "earpods", "powerbeats", "beatsx", "urbeats", "beats (studio|solo|fit|flex)",
        // Sony's wireless (WH-1000XM6, WF-C510) and wired (MDR-ZX110) model numbers; its speakers
        // are SRS-. The neckbands' WI- is left out, because Wi-Fi starts with it too.
        "wh-", "wf-", "mdr-",
        // Bose, whose speakers are SoundLink; Sennheiser; Audio-Technica (ATH-M50x).
        "quietcomfort", "momentum", "accentum", "ath-",
        // Office and gaming headsets: Jabra (its speakerphones are Speak), Poly, SteelSeries.
        "jabra evolve", "poly voyager", "blackwire", "arctis",  // not a text: looked for in names.
    ]
}
