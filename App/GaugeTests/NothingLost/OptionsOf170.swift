import Foundation
import GaugeCore
import GaugeUI
import Testing

/// One option of 1.7.0: where its control is now, what it shows for the value that was saved, and what
/// using it saves.
struct OptionOf170: CustomTestStringConvertible, Sendable {
    enum Page: Sendable {
        case module(String, SettingsTab)
        /// A tab of the App Switcher's page.
        case switcher(String)
        case general
        case combined
        /// The popover of the Combined reading with this id.
        case reading(String)
        /// The switches beside the pages' names.
        case sidebar
    }

    /// How the option is changed. The first text is the control's name.
    enum Control: Sendable {
        /// Turned the other way. `hides` is what it stands for in a list of hidden things, `lists` in one
        /// of chosen things.
        case toggle(String, hides: String? = nil, lists: String? = nil)
        /// A button, such as one that takes something off a list.
        case press(String)
        case menu(String, shows: String, pick: String)
        /// One of several segments or pictures.
        case segment(shows: String, pick: String)
        /// Moved one step up.
        case slider(String, shows: Double)
        case color(String, shows: String)
    }

    /// The key 1.7.0 reads.
    let key: String
    let page: Page
    let control: Control
    /// The saved value as text once the control was used; nil when the key is gone, which 1.7.0 reads as
    /// the default.
    let saves: String?
    /// Settings that differ from `settings-1.7.0.json`, for an option that would not show with those.
    var given: [String: any Sendable] = [:]
    /// Other keys that are always saved along.
    var alongWith: [String] = []

    var testDescription: String { key }

    init(
        _ key: String, _ page: Page, _ control: Control, saves: String?, given: [String: any Sendable] = [:],
        alongWith: [String] = []
    ) {
        self.key = key
        self.page = page
        self.control = control
        self.saves = saves
        self.given = given
        self.alongWith = alongWith
    }
}

extension OptionOf170 {
    /// The second copy of CPU's item alone, which has a text style.
    private static let textItem: [String: any Sendable] = ["item.cpu.instances": ["cpu#2"]]
    /// The switcher with pictures of windows.
    private static let pictures: [String: any Sendable] = ["switcher.layout": "previews"]

    static let all =
        app + cpuAndGPU + memory + keepAwakeAndBluetooth + switcher + batteryAndSensors + network + disk + sound
        + combined

    /// A reading in a text style: the one of the settings is a graph.
    private static let textReading: [String: any Sendable] = [
        "combined.entry.temperature:value.textSize": "small", "combined.entry.temperature:value.textWeight": "medium",
    ]
    /// All that is saved of the look of CPU's reading.
    private static let looks = ["showValue", "color", "graphWidth", "textSize", "textWeight"]

    private static let combined = [
        // Its style, with the look moving along.
        OptionOf170(
            "combined.entries", .reading("cpu:graph"), .segment(shows: "Graph", pick: "Ring"),
            saves: "( cpu:ring , cpu.gpu:ring , temperature:value , battery.device.aa-bb-cc-dd-ee-ff:value )",
            alongWith: looks.flatMap { ["combined.entry.cpu:graph.\($0)", "combined.entry.cpu:ring.\($0)"] }),
        OptionOf170(
            "combined.entries", .combined, .press("Remove CPU, Graph"),
            saves: "( cpu.gpu:ring , temperature:value , battery.device.aa-bb-cc-dd-ee-ff:value )",
            alongWith: looks.map { "combined.entry.cpu:graph.\($0)" }),
        OptionOf170(
            "combined.entry.cpu:graph.showValue", .reading("cpu:graph"), .toggle("Show the value next to it"),
            saves: "0"),
        OptionOf170(
            "combined.entry.cpu:graph.color", .reading("cpu:graph"),
            .menu("Colour", shows: "Custom", pick: "Automatic"), saves: nil),
        OptionOf170(
            "combined.entry.cpu:graph.graphWidth", .reading("cpu:graph"), .segment(shows: "Wide", pick: "Narrow"),
            saves: "narrow"),
        OptionOf170(
            "combined.entry.temperature:value.textSize", .reading("temperature:value"),
            .segment(shows: "Small", pick: "Regular"), saves: nil, given: textReading),
        OptionOf170(
            "combined.entry.temperature:value.textWeight", .reading("temperature:value"),
            .segment(shows: "Medium", pick: "Semibold"), saves: "semibold", given: textReading),
        OptionOf170("combined.dropdown", .combined, .toggle("Memory", lists: "memory"), saves: "( cpu )"),
    ]

    private static let app = [
        OptionOf170(
            "sampling.intervalSeconds", .general, .segment(shows: "Medium", pick: "Fast"), saves: "1"),
        OptionOf170(
            "display.temperatureUnit", .general,
            .segment(shows: "Fahrenheit", pick: "Celsius"), saves: "celsius"),
        OptionOf170("history.enabled", .general, .toggle("Keep history"), saves: "0"),
        OptionOf170("module.memory.enabled", .sidebar, .toggle("Memory"), saves: "0"),
        OptionOf170("combined.enabled", .sidebar, .toggle("Combined"), saves: "0"),
        OptionOf170("switcher.enabled", .sidebar, .toggle("App Switcher"), saves: "0"),
    ]

    private static let cpuAndGPU = [
        OptionOf170(
            "cpu.topProcessCount", .module("cpu", .dropdown), .menu("Top processes", shows: "10", pick: "3"),
            saves: "3"),
        OptionOf170("cpu.groupsProcesses", .module("cpu", .dropdown), .toggle("Group by app"), saves: "1"),
        OptionOf170(
            "cpu.groupCores", .module("cpu", .dropdown), .toggle("Group cores by type"), saves: "0",
            given: ["cpu.showCores": true]),
        // Off since "Show cores" was; hidden beside it was the load average.
        OptionOf170(
            "dropdown.cpu.hidden", .module("cpu", .dropdown), .toggle("Cores", hides: "cores"),
            saves: "( loadAverage )",
            alongWith: ["dropdown.cpu.sections"]),
        OptionOf170(
            "dropdown.cpu.color.user", .module("cpu", .dropdown), .color("User", shows: "#112233FF"),
            saves: "#FF0000FF"),
        OptionOf170(
            "item.cpu.style", .module("cpu", .menuBar), .segment(shows: "Graph", pick: "Ring"), saves: "ring"),
        OptionOf170(
            "item.cpu.showValue", .module("cpu", .menuBar), .toggle("Show the value next to it"), saves: "0"),
        OptionOf170(
            "item.cpu.color", .module("cpu", .menuBar), .menu("Colour", shows: "Custom", pick: "Automatic"),
            saves: nil),
        OptionOf170(
            "item.cpu.graphWidth", .module("cpu", .menuBar), .segment(shows: "Wide", pick: "Narrow"),
            saves: "narrow"),
        OptionOf170(
            "item.cpu#2.textSize", .module("cpu", .menuBar), .segment(shows: "Small", pick: "Regular"), saves: nil,
            given: textItem),
        OptionOf170(
            "item.cpu#2.textWeight", .module("cpu", .menuBar), .segment(shows: "Medium", pick: "Semibold"),
            saves: "semibold", given: textItem),
        OptionOf170(
            "item.cpu.warning.enabled", .module("cpu", .alerts), .toggle("Turn red past a limit"), saves: "0"),
        OptionOf170(
            "item.cpu.warning.threshold", .module("cpu", .alerts), .slider("Limit", shows: 0.85), saves: "0.9"),
        OptionOf170("item.cpu.alert.enabled", .module("cpu", .alerts), .toggle("Notify Me"), saves: "0"),
        OptionOf170(
            "item.cpu.gpu.style", .module("gpu", .menuBar), .segment(shows: "Ring", pick: "Bar"), saves: "bar"),
    ]

    private static let memory = [
        OptionOf170(
            "memory.topProcessCount", .module("memory", .dropdown), .menu("Top processes", shows: "3", pick: "None"),
            saves: "0"),
        OptionOf170("memory.groupsProcesses", .module("memory", .dropdown), .toggle("Group by app"), saves: "1"),
        OptionOf170(
            "memory.inactiveIsFree", .module("memory", .menuBar), .toggle("Count inactive memory as free"),
            saves: "0"),
    ]

    private static let keepAwakeAndBluetooth = [
        OptionOf170(
            "keepAwake.keepsDisplayOn", .module("keepAwake", .options), .toggle("Keep the display on too"),
            saves: "0"),
        OptionOf170(
            "keepAwake.batteryLimit", .module("keepAwake", .options),
            .menu("Stop at battery level", shows: "30%", pick: "10%"), saves: "10"),
        OptionOf170(
            "battery.airPodsAsOneItem", .module("bluetooth", .menuBar), .toggle("AirPods as one item"), saves: "0"),
        OptionOf170(
            "item.battery.device.aa-bb-cc-dd-ee-ff.enabled", .module("bluetooth", .menuBar),
            .press("Remove Magic Mouse"), saves: "0",
            alongWith: ["item.battery.device.aa-bb-cc-dd-ee-ff.instances", "menuBar.order"]),
        OptionOf170(
            "item.battery.devices.warning.enabled", .module("bluetooth", .alerts),
            .toggle("Turn red below a limit"), saves: "0"),
        OptionOf170(
            "item.battery.devices.warning.threshold", .module("bluetooth", .alerts), .slider("Limit", shows: 0.2),
            saves: "0.25"),
        OptionOf170(
            "item.battery.devices.alert.enabled", .module("bluetooth", .alerts), .toggle("Notify Me"), saves: "1"),
    ]

    private static let batteryAndSensors = [
        OptionOf170(
            "battery.menuBarValue", .module("battery", .menuBar),
            .menu("Menu bar shows", shows: "Time Remaining", pick: "Charge"), saves: "charge"),
        OptionOf170(
            "battery.lookPerPowerState", .module("battery", .options),
            .toggle("Different style for each power state"), saves: "0"),
        OptionOf170(
            "battery.style.charging", .module("battery", .options), .menu("Charging", shows: "Ring", pick: "Bar"),
            saves: "bar"),
        OptionOf170(
            "battery.style.onBattery", .module("battery", .options),
            .menu("On battery", shows: "Bar", pick: "Histogram"), saves: "histogram"),
        OptionOf170(
            "battery.style.charged", .module("battery", .options),
            .menu("Charged", shows: "Symbol & Value", pick: "Label & Value"), saves: "labelValue"),
        OptionOf170(
            "battery.topProcessCount", .module("battery", .dropdown), .menu("Energy use", shows: "3", pick: "5"),
            saves: "5"),
        OptionOf170("battery.groupsProcesses", .module("battery", .dropdown), .toggle("Group by app"), saves: "1"),
        OptionOf170(
            "sensors.hiddenGroups", .module("sensors", .dropdown), .toggle("Battery", hides: "battery"), saves: "( )"),
    ]

    private static let network = [
        OptionOf170(
            "network.rateAllInterfaces", .module("network", .options),
            .menu("Count speed on", shows: "en0", pick: "All adapters"), saves: "1"),
        OptionOf170(
            "network.rateInterface", .module("network", .options),
            .menu("Count speed on", shows: "en0", pick: "Automatic"), saves: ""),
        OptionOf170(
            "network.rateUnit", .module("network", .options), .menu("Units", shows: "Mbps", pick: "kB/s"),
            saves: "kilobytes"),
        OptionOf170(
            "network.rateDecimals", .module("network", .options), .segment(shows: "1", pick: "2"), saves: "2"),
        OptionOf170(
            "network.showPublicAddress", .module("network", .options), .toggle("Show public IP address"),
            saves: "0"),
        OptionOf170(
            "network.showWiFiName", .module("network", .options), .toggle("Show Wi-Fi network name"), saves: "0"),
        OptionOf170(
            "network.graphLayout", .module("network", .dropdown), .segment(shows: "Overlaid", pick: "Centred"),
            saves: "centred"),
        OptionOf170("network.groupsProcesses", .module("network", .dropdown), .toggle("Group by app"), saves: "1"),
        OptionOf170(
            "network.showInactiveAdapters", .module("network", .dropdown),
            .toggle("Show adapters that aren't connected"), saves: "1"),
    ]

    private static let switcher = [
        OptionOf170(
            "switcher.shortcut.allWindows.enabled", .switcher("shortcuts"), .toggle("All windows"), saves: "0"),
        OptionOf170(
            "switcher.replacesSystemSwitcher", .switcher("shortcuts"),
            .toggle("Replace macOS's shortcuts on the same keys"), saves: "1"),
        OptionOf170(
            "switcher.layout", .switcher("appearance"),
            .segment(shows: "App Icons and Pictures", pick: "App Icons and Titles"), saves: "simple"),
        OptionOf170(
            "switcher.previewSize", .switcher("appearance"), .segment(shows: "Large", pick: "Extra Large"),
            saves: "extraLarge"),
        OptionOf170(
            "switcher.showsHints", .switcher("appearance"), .toggle("Show which keys can be used"), saves: "1"),
        OptionOf170(
            "switcher.maximumColumns", .switcher("appearance"),
            .menu("Most windows in a row", shows: "6", pick: "Automatic"), saves: "0", given: pictures),
        OptionOf170(
            "switcher.minimalPreviews", .switcher("appearance"), .toggle("Show only the pictures"), saves: "0",
            given: pictures),
        OptionOf170(
            "switcher.placement", .switcher("appearance"),
            .menu("Open on the display", shows: "With the menu bar", pick: "With the window in use"),
            saves: "activeWindow"),
        OptionOf170(
            "switcher.appearanceDelay", .switcher("appearance"), .slider("Wait before opening", shows: 200),
            saves: "225"),
        OptionOf170(
            "switcher.ignoresHover", .switcher("appearance"), .toggle("Ignore the pointer until it clicks"),
            saves: "0"),
        OptionOf170(
            "switcher.minimizedPlacement", .switcher("windows"), .segment(shows: "At the End", pick: "Not at All"),
            saves: "hidden"),
        OptionOf170(
            "switcher.hiddenAppsLikeMinimized", .switcher("windows"),
            .toggle("Treat hidden apps' windows the same"), saves: "1"),
        OptionOf170(
            "switcher.showsFullscreen", .switcher("windows"), .toggle("List fullscreen windows"), saves: "1"),
        OptionOf170(
            "switcher.currentDesktopOnly", .switcher("windows"), .toggle("Leave out windows on other Spaces"),
            saves: "0"),
        OptionOf170(
            "switcher.currentDisplayOnly", .switcher("windows"), .toggle("Leave out windows on other displays"),
            saves: "0"),
        OptionOf170("switcher.oneEntryPerApp", .switcher("windows"), .toggle("List each app once"), saves: "0"),
        OptionOf170(
            "switcher.windowlessApps", .switcher("windows"), .segment(shows: "All", pick: "Finder"), saves: "finder",
            given: ["switcher.oneEntryPerApp": false]),
        OptionOf170(
            "switcher.appRules", .switcher("apps"), .menu("Finder", shows: "Never listed", pick: "Always listed"),
            saves: "com.apple.finder = showWithoutWindows"),
    ]

    /// The speakers, and an output that isn't connected.
    private static let awayOutput = Data(
        #"""
        [{"uid":"TV","name":"Living Room","isVirtual":false},
        {"uid":"BuiltInSpeakerDevice","name":"Speakers","isVirtual":false}]
        """#.utf8)

    private static let disk = [
        OptionOf170(
            "disk.menuBarValue", .module("disk", .menuBar), .segment(shows: "Free Space", pick: "Used"), saves: "used"),
        OptionOf170(
            "disk.countsPurgeableAsFree", .module("disk", .menuBar), .toggle("Count purgeable space as free"),
            saves: "1"),
        // The dropdown and Combined follow it too, so it is there without a disk in the menu bar.
        OptionOf170(
            "disk.countsPurgeableAsFree", .module("disk", .menuBar), .toggle("Count purgeable space as free"),
            saves: "1", given: ["item.disk.enabled": false, "item.disk.volume.1A2B3C4D.enabled": false]),
        OptionOf170(
            "item.disk.volume.1A2B3C4D.enabled", .module("disk", .menuBar), .press("Remove Backup"), saves: "0",
            alongWith: ["item.disk.volume.1A2B3C4D.instances", "menuBar.order"]),
        OptionOf170(
            "disk.activityMode", .module("disk", .dropdown), .segment(shows: "Per Disk", pick: "Total"),
            saves: "total"),
        OptionOf170(
            "disk.showNetwork", .module("disk", .dropdown), .toggle("Network disks"), saves: "1",
            alongWith: ["dropdown.disk.sections"]),
        OptionOf170(
            "disk.showRemovable", .module("disk", .dropdown), .toggle("Removable disks"), saves: "1",
            alongWith: ["dropdown.disk.sections"]),
        OptionOf170(
            "disk.showNotMounted", .module("disk", .dropdown), .toggle("Not mounted"), saves: "0",
            alongWith: ["dropdown.disk.sections"]),
    ]

    private static let sound = [
        OptionOf170(
            "sound.apps.hideInactive", .module("sound", .dropdown), .toggle("Hide apps that aren't playing"),
            saves: "0"),
        // Both lists have a switch of the same name, each after its heading.
        OptionOf170(
            "sound.priority.output.enabled", .module("sound", .options), .toggle("Output priority"), saves: "0",
            alongWith: ["sound.priority.output.list"]),
        OptionOf170(
            "sound.priority.input.enabled", .module("sound", .options), .toggle("Microphone priority"), saves: "1",
            alongWith: ["sound.priority.input.list"]),
        OptionOf170(
            "sound.finerVolumeSteps", .module("sound", .options), .toggle("Finer volume key steps"), saves: "0"),
        OptionOf170(
            "sound.lowerOnHeadphonesDisconnect", .module("sound", .options),
            .toggle("Lower volume when headphones disconnect"), saves: "0"),
        OptionOf170(
            "sound.disconnectVolume", .module("sound", .options), .slider("Lower to", shows: 0.4), saves: "0.45"),
        OptionOf170(
            "sound.micMute.callAppsUnmute", .module("sound", .options), .toggle("Let call apps turn off Mic Mute"),
            saves: "0"),
        OptionOf170(
            "sound.cycleOutputs", .module("sound", .options), .toggle("Headphones", lists: "Headphones"),
            saves: "( BuiltInSpeakerDevice, Headphones )"),
        OptionOf170(
            "sound.priority.output.list", .module("sound", .options), .press("Remove Living Room"),
            saves: "isVirtual :false, name : Speakers , uid : BuiltInSpeakerDevice",
            given: ["sound.priority.output.list": awayOutput]),
        OptionOf170("sound.apps.hidden", .module("sound", .dropdown), .press("Show Safari"), saves: ""),
    ]
}
