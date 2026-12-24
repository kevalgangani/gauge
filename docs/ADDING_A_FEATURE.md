# Adding a feature

A feature is a module of its own that puts one or more items in the menu bar, has a dropdown and a page in Settings. This guide builds one from an empty target. It uses two modules to copy from:

- **`KeepAwakeFeature`** is the smallest one with everything you can see: an item, a dropdown with a ring, an option, a page in Settings and shortcuts.
- **`CPUFeature`** is the one to copy for anything that reads the system: a reader, a model, sections, graphs, history, processes.

Read [ARCHITECTURE.md](ARCHITECTURE.md) first. In the code below, `<Name>` is your feature (`Memory`) and `<id>` its id (`"memory"`).

## 1. The empty module

| What | Name |
|---|---|
| SwiftPM target and folder | `Sources/<Name>Feature` |
| The class that conforms to `Feature` | `<Name>Monitor` |
| Test target and folder | `Tests/<Name>FeatureTests` |

All paths are in `Packages/GaugeKit`. The Xcode project never changes.

**`Package.swift`**: a target, a test target, and the feature among the dependencies of `GaugeFeatures`.

```swift
.target(
    name: "<Name>Feature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
    resources: [.process("Resources/Localizable.xcstrings")]),
.testTarget(
    name: "<Name>FeatureTests",
    dependencies: ["<Name>Feature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
```

A feature never depends on another feature.

**`Resources/Localizable.xcstrings`**, empty to begin with:

```json
{ "sourceLanguage" : "en", "strings" : { }, "version" : "1.0" }
```

**`LocalizedStringResource+Module.swift`**, so that text outside a view can name this module's catalog:

```swift
import Foundation

extension LocalizedStringResource.BundleDescription {
    /// This module's resource bundle, where its String Catalog lives.
    static var <name>Feature: Self { .atURL(Bundle.module.bundleURL) }
}
```

## 2. The monitor and the registry

The smallest feature that shows up:

```swift
import GaugeCore
import GaugeUI
import SwiftUI

/// One sentence saying what it does.
public final class <Name>Monitor: Feature {
    /// Stable identifier, `"<id>"`. Saved in settings: never changes.
    public static let id: FeatureID = "<id>"
    public static let displayName = LocalizedStringResource("<Name>", bundle: .<name>Feature)
    public static let symbolName = "gauge.cpu"  // an SF Symbol or one of Gauge's own
    public static let tint = Color.blue
    public static let summary = LocalizedStringResource("What it is for.", bundle: .<name>Feature)

    public init() {}
    /// `false` hides the feature, for hardware this Mac lacks. Cheap and the same all along.
    public var isAvailable: Bool { true }
    public var menuBarItems: [MenuBarItem] { [] }
    public var detailView: AnyView { AnyView(EmptyView()) }
    public func start(sampler: Sampler) {}
    public func stop() {}
    public func detailDidOpen() {}
    public func detailDidClose() {}
}
```

Then:

1. **`Sources/GaugeFeatures/FeatureRegistry.swift`**: import the module and add it to `makeAll()`. The order there is the menu bar's order for a new user.
2. **`App/Gauge/SettingsDestination.swift`**: add the id to `sidebarOrder`. A module that isn't named there comes last.
3. **`App/Gauge/Welcome/WelcomeItem.swift`**: a card in `WelcomeItem.all`, at the same place as in `sidebarOrder`, such as `WelcomeItem(id: "<id>", subtitle: "What it shows", shows: .item("<id>"))`. The subtitle goes in the app's `Localizable.xcstrings`.
4. The symbol is an SF Symbol, which tiles and rows draw filled, or one of Gauge's own: then draw it in `GaugeIcon.drawings`. Every icon keeps to one standard, and `GaugeIconTests`, `MenuBarIconLayoutTests` and `IconStandardTests` measure it:
   - It is solid and stands on a canvas 13 points high: a wide one 17 points wide and from 1 to 12, a square or round one 13 by 13, a tall one 11 wide. Only the menu bar's battery is wider. On a tile and in a row an icon is 13 points wide at most, so that all have the same room around them; a wide one has a drawing of its own for that in `GaugeIcon.signs`.
   - It is never scaled. Its sizes are odd, as a tile's 21 points are, so it stands in the exact middle without Retina too. Straight edges lie on whole points.
   - In the menu bar it is one point higher than the digits above and below, or two, and the value starts 4 to 5 points after it.
   - Where its item has a value, let it fill up with the reading's `fraction`.
5. A module that should be **off until switched on** says `public static let isOnByDefault = false`, as Clock does.

Some tests list every module, and fail until yours is in them. That is on purpose:

- `GaugeFeaturesTests/FeatureRegistryTests`: the order, and each module's summary and colour.
- `GaugeFeaturesTests/CombinedBlocksTests`: which sections an open block of Combined shows.
- `GaugeFeaturesTests/OpenedDropdownsTests`: which sections its dropdown shows somebody who changed nothing.
- `App/GaugeTests/ModuleTabsTests`: the sidebar's order, and which modules are its last.
- `App/GaugeTests/Welcome/WelcomeModelTests`: a card for every module.
- `GaugeFeaturesTests/OtherLanguageTests`: every module with a catalog is looked up in another language.
- `App/GaugeTests/NothingLost/StandInModules`: your module on a made-up reader, among those that check that looking at Settings changes nothing.

A new module with an item that is on by default also changes what 1.7.0 users see after updating. `MenuBarOf170Tests` guards that, so keep new items off (`defaultEnabled: false`) unless that is the point.

## 3. Menu bar items

A feature never draws in the menu bar. It describes items, and `MenuBarLabel` draws them in the style the user picked.

```swift
public var menuBarItems: [MenuBarItem] {
    [MenuBarItem(
        id: "<id>", title: Self.displayName, caption: Self.displayName,
        summary: LocalizedStringResource("What the item shows.", bundle: .<name>Feature),
        symbolName: Self.symbolName, tint: .blue, defaultEnabled: false,
        reading: { [model] in
            MenuBarReading(
                valueText: model.displayed.map { Formatters.percent($0) }, fraction: model.displayed,
                history: model.history.elements, historyRange: 0...1, warningValue: model.displayed,
                reservedValueTexts: [Formatters.percent(1)])
        })]
}
```

- Item ids are saved: unique in the whole app, stable for good.
- `valueText: nil` shows "—" and dims the item. `reservedValueTexts` holds the widest text, so the item doesn't change width.
- Read the `@Observable` model inside `reading`, so the label stays live. Capture the model, not `self`.
- `supportedStyles` is `MenuBarStyle.standard` unless you say otherwise; the first is the default.

**A limit that turns the item red** is a `warningRule`, with `formatThreshold` to write it:

```swift
warningRule: .fullness(margin: 0.05),
formatThreshold: { Formatters.percent($0) },
```

`WarningRule.fullness` is the rule for a share of something: 50% to 100% in steps of 5%, 90% and off by default. Anything else is a `WarningRule(comparison:range:step:defaultThreshold:defaultEnabled:margin:)`.

`margin` is how far back inside the limit the value must come before the red goes, a little more than the value moves from one reading to the next. Settings builds the switch, the slider and "Notify Me" by itself. A rule with no limit to move is `WarningRule.onOff`, and needs `alertReason`, the sentence the notification says.

**The dropdown warns by the same rule and the same memory**, never by a comparison of its own. The app gives it `\.warningStates`:

```swift
@Environment(\.warningStates) private var warnings
...
let wasPast = warnings?.isPast(limit, itemID: "<id>") == true
let isPast = rule.isTriggered(value: value, threshold: limit, enabled: true, wasTriggered: wasPast)
```

Say it in words or with a symbol as well as in red: `WarningLabel` does both. `OverviewRow(warning:)` colours the symbol only; Combined, which has none, puts a triangle before the value. So the value itself must say what is wrong, as "High" does.

## 4. Reading the system

Keep three things apart, as `CPUFeature` does:

- **Reader**: a `Sendable` protocol with one blocking `read` that returns a value or throws, and the real one, which calls `SystemKit`. New system calls go into `SystemKit` (see [PRIVATE_APIS.md](PRIVATE_APIS.md) for private ones). Tests use a fake.
- **Model**: `@MainActor @Observable`. It reads off the main actor with `readInBackground`, keeps the last value and a `RingBuffer` of history, and says how good they are with `SampleStatus`. `FailureCounter` turns failed reads into that status by the one rule every module follows, and logs when it changes. Arithmetic goes into pure functions.
- **Views**: draw the model. They never read the system.

The reader, in `Reader/<Name>Reading.swift`:

```swift
/// A source of readings. Tests substitute a scripted one.
public protocol <Name>Reading: Sendable {
    /// Reads now; it may block.
    func read() throws -> Double
}

/// Reads this Mac.
public struct System<Name>Reader: <Name>Reading {
    public init() {}

    public func read() throws -> Double {
        0.5  // Call SystemKit here.
    }
}
```

The model, in `Model/<Name>Model.swift`:

```swift
import GaugeCore
import Observation

@MainActor @Observable
final class <Name>Model {
    private(set) var value: Double?
    private(set) var status: SampleStatus = .stale
    private(set) var history = RingBuffer<Double>(capacity: 600)
    /// Counts stored values, so history records each one once.
    @ObservationIgnored private(set) var sampleStamp = 0
    /// Whether to also read what only the open dropdown shows, such as processes.
    @ObservationIgnored var includesProcesses = false
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private var failures = FailureCounter(category: "<id>", subject: "<Name>")
    @ObservationIgnored private let reader: any <Name>Reading

    init(reader: any <Name>Reading) { self.reader = reader }

    /// What views and the menu bar show: nothing once reading has failed for good.
    var displayed: Double? { status == .unavailable ? nil : value }
    /// A spinner until the first value, "—" after failures.
    var loadState: LoadState { LoadState(status: status, hasData: value != nil) }

    func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    /// Forgets the last reading when the feature stops: shown again much later it would look current.
    func clear() {
        gate.drop()
        failures.reset()
        (value, status) = (nil, .stale)
    }

    private func sampleOnce() async {
        let drops = gate.drops
        let read = await readInBackground { [reader] in try reader.read() }
        guard drops == gate.drops else { return }  // It was stopped meanwhile.
        switch read {
        case .success(let new):
            (value, status, sampleStamp) = (new, failures.success(), sampleStamp + 1)
            history.append(new)
        case .failure(let error):
            // The last value stays for two failed reads in a row; the third makes it unavailable.
            status = failures.failure(error, hasValue: value != nil)
        }
    }
}
```

Everything on screen derives from `displayed`, so an old value never stands there as current.

**When it reads.** The app calls these; don't start anything in `init`. It starts a feature when somebody needs it: for an item in the menu bar, an alert, a reading in Combined, or a dropdown, or its picture in Settings, that shows the feature or a line about it. Whenever yours is started it has to read what its items and its `relatedValue` need.

```swift
private var subscription: SamplerSubscription?

public func start(sampler: Sampler) {
    subscription?.cancel()
    subscription = sampler.subscribe { [weak model] in await model?.sample() }
    sampleNow()  // Don't make the user wait for the first tick.
}

public func stop() {
    subscription?.cancel()
    subscription = nil
    model.clear()
}

public func sampleNow() { Task { [model] in await model.sample() } }
```

A rate needs a previous reading: then also implement `resetBaseline()`, and call it from `start`. The app calls it after a pause and after the Mac slept. A model that goes from `.unavailable` back to a first reading that is only a baseline forgets its old value, as `CPUModel` does, or that would stand there as new.

**Read what is only looked at only while somebody looks.** Process lists, every sensor, anything expensive:

```swift
private var openDetails = DetailOpenCount()

public func detailDidOpen() {
    openDetails.open()
    model.includesProcesses = true
    sampleNow()
}

public func detailDidClose() {
    if openDetails.close() { model.includesProcesses = false }
}
```

Several views can show one dropdown at once (two items, the preview in Settings), hence the count.

Two more places show less than a whole dropdown. Both call the two above unless you say otherwise:

- **Combined**, while only your overview is on screen, calls `summaryDidOpen()` and `summaryDidClose()`. If the overview needs only what the sampler reads, conform to `SamplingFeature` instead of `Feature`: it answers with one `sampleNow()`.
- **The preview in Settings** calls `previewDidOpen()` and `previewDidClose()`. It may stay open for long, so a list of processes is read once for it. `ProcessListReading` keeps count of both kinds of view and says whether a list is needed; copy `CPUMonitor` and `CPUModel`.

## 5. The dropdown

### The monitor, put together

With a model, preferences (step 6) and a dropdown, `<Name>Monitor` from step 2 gets these in place of its empty ones:

```swift
let model: <Name>Model
let preferences: <Name>Preferences
public let dropdownCustomization: DropdownCustomization?

public convenience init() {
    self.init(reader: System<Name>Reader(), preferences: <Name>Preferences())
}

init(reader: any <Name>Reading, preferences: <Name>Preferences, settings: SettingsStore = SettingsStore()) {
    model = <Name>Model(reader: reader)
    self.preferences = preferences
    dropdownCustomization = <Name>Dropdown.customization(settings: settings)
}

public var detailView: AnyView {
    AnyView(<Name>DetailView(model: model, customization: dropdownCustomization))
}
```

Tests make it with a fake reader and settings in memory, through that second `init`.

### Sections

Name the sections and colours in a `<Name>Dropdown` enum (see `CPUDropdown`). The ids are saved and never change.

```swift
enum <Name>Dropdown {
    static let graph = DropdownSection(
        id: "graph", title: LocalizedStringResource("Usage history", bundle: .<name>Feature), isInCombined: true)
    static let details = DropdownSection(
        id: "details", title: LocalizedStringResource("Details", bundle: .<name>Feature))
    static let sections = [DropdownSection.overview, graph, details, .apps]
    /// The sections with something in them on this Mac now.
    static let present: Set = [DropdownSection.overview.id, graph.id, details.id]

    static let usage = DropdownColorWell(
        id: "usage", title: LocalizedStringResource("Usage", bundle: .<name>Feature),
        defaultColor: GaugeColor.capacity)

    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: <Name>Monitor.id, sections: sections, colorWells: [usage, .sectionTitles],
            settings: settings, present: { present })
    }
}
```

The monitor makes it once (`dropdownCustomization = <Name>Dropdown.customization(settings: settings)`) and returns it from `dropdownCustomization`. That is what gives the page a Dropdown tab, with a preview.

### The view

`SectionedDropdown` shows the header and the sections the user chose, in their order, and draws the apps row itself.

```swift
struct <Name>DetailView: View {
    let model: <Name>Model
    let customization: DropdownCustomization?

    var body: some View {
        SectionedDropdown(customization: customization, sections: <Name>Dropdown.sections) {
            DropdownHeader(title: <Name>Monitor.displayName)
        } section: { id in
            switch id {
            case DropdownSection.overview.id: <Name>Overview(model: model)
            case <Name>Dropdown.graph.id: <Name>History(model: model)
            default: <Name>Details(model: model)  // A `Tile` of your own.
            }
        }
    }
}
```

`<Name>Overview` and `<Name>History` follow below; the third is a `Tile` with rows:

```swift
struct <Name>Details: View {
    let model: <Name>Model

    var body: some View {
        Tile(title: <Name>Dropdown.details.title) {
            ValueRow(
                label: LocalizedStringResource("Used", bundle: .<name>Feature),
                value: model.loadState.text(model.displayed.map { Formatters.percent($0) }))
        }
    }
}
```

`present:` says which sections have something to show on this Mac now; the dropdown leaves the others out, and so does Combined. It is called while drawing, so read only what views can observe: Network leaves out its public address until that is allowed.

`DropdownHeader(title:value:)` draws the name and two buttons. `value` isn't drawn there: it is for a module without an overview, and Combined shows it beside the name ("2 devices"). Leave it out where a ring says it already.

Colours come from `GaugeColor` and, where the user can change them, from the palette: `@Environment(\.dropdownPalette) private var palette`, then `palette.color(<Name>Dropdown.usage)`. A new meaning gets a new name in `GaugeColor`, a system colour.

### The overview

A ring beside up to three readings.

```swift
struct <Name>Overview: View {
    let model: <Name>Model
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        let parts = model.displayed.map { [RingPart(fraction: $0, color: palette.color(<Name>Dropdown.usage))] }
        let text = model.loadState.text(model.displayed.map { Formatters.percent($0) })
        OverviewSection(rows: [
            OverviewRow(
                id: "used", symbolName: "gauge.cpu", value: text,
                label: LocalizedStringResource("Used", bundle: .<name>Feature))
        ]) {
            RingView(
                parts: parts ?? [], valueText: text,
                label: LocalizedStringResource("<Name> usage", bundle: .<name>Feature),
                isAvailable: model.loadState != .unavailable)
        }
    }
}
```

`loadState.text(_:)` leaves the value empty while loading and writes "—" after a failure. Give the overview the same number of rows in every state, so the dropdown doesn't change height.

### Graphs

A graph is a `HistorySection`: live, or up to 30 days of recorded history, picked from a menu beside its title. One `HistoryChartSpec` describes its lines for both, so they can't differ. The monitor returns the same spec from `historyCharts` (step 8).

```swift
enum <Name>Charts {
    static let usage = HistoryChartSpec(
        id: "<id>", title: LocalizedStringResource("<Name>", bundle: .<name>Feature),
        layout: .lines([
            HistoryLine(
                seriesKey: "<id>.usage", label: <Name>Dropdown.usage.title,
                color: <Name>Dropdown.usage.defaultColor, wellID: <Name>Dropdown.usage.id)
        ]),
        scale: .fixed(0...1), format: { Formatters.percent($0) })
}

struct <Name>History: View {
    let model: <Name>Model

    var body: some View {
        let text = model.loadState.text(model.displayed.map { Formatters.percent($0) })
        HistorySection(
            title: <Name>Dropdown.graph.title,
            graph: .recorded(
                <Name>Charts.usage,
                [LiveLine(seriesKey: "<id>.usage", samples: model.history.elements, text: text)]),
            label: LocalizedStringResource("<Name> history", bundle: .<name>Feature),
            loadState: model.loadState)
    }
}
```

A section has a few options:

- `opensAt: .day` draws that range until the user picks one, once something of it is recorded. Battery opens at a day, since ten minutes of charge say little.
- `.recorded(chart, lines, showsLegend: false)` leaves out the live legend, where the one value already stands beside the graph.
- `.footer { ... }` adds lines under the graph, inside the section, such as Battery's time on battery. An open block of Combined leaves them out.

Use `scale: .fixed` when the values have a natural maximum, the same one the ring and the menu bar item use. `.peak(floor:)` follows the values; then an ordinary reading can look like the top.

### Rows

Sections are `Tile(title:)`s, except the overview and history. Use the shared rows before drawing your own:

| Part | For |
|---|---|
| `ValueRow` | A name and its value. |
| `BarRow` | A name, a bar and a value. |
| `DisclosureRow` | A row that opens to show more. Leave out `trailing` when it has no value. |
| `SwitchRow` | A name and its switch. |
| `DropdownNote` | A grey sentence, in place of something or about it. |
| `ProcessSection` | The busiest apps or processes, with their actions (CPU, Memory). Rows come from `ProcessOwners.rows(...)`. |
| `LegendRow`, `LoadStateView`, `WarningLabel`, `RelatedModuleRow`, `PairRow`, `CapacityBar` | What their names say. |

`Tile` draws its own title and hairline: add no backgrounds, borders or shadows.

### Combined

A module's block in the Combined dropdown is its name, its header's value and its overview, with nothing to add. Opened, it adds the sections marked `isInCombined` that the user hasn't hidden: the main graph and the busiest processes, which draw themselves in short.

- A marked section can have nothing in it (no temperature sensor, a process list set to None). Leave its id out of `present:` then, so the block doesn't open to nothing.
- An open block draws the live graph without its title, menu, footer or legend. Where the graph's colours mean something else in the ring above it, pass `keepsLegendInCombined: true`.
- A dropdown without an overview shows its first section in the block, under the name. One whose overview isn't an `OverviewSection` says `hasNameInSummary` is `false`, so the name is put above it.

### A command

`menuItems` returns at most one command, such as "Open Activity Monitor". It is the button at the left of the title bar and a line of the items' right-click menu.

## 6. Settings

A module has one page with up to four tabs. A tab with nothing on it isn't shown. The app builds what every module has; you add what is yours:

- **Whole groups** with `settingsSections(in:)`: return `Section`s, without a `Form`.
- **Rows in a group the app builds** with `settingsRows(in:)`: return bare rows.

| Tab | From the app | Yours |
|---|---|---|
| `.menuBar` | The menu bar, the items, their styles and options | `settingsRows(in: .itemOptions(itemID:))` in an item's options; groups with `settingsSections(in: .menuBar)` |
| `.dropdown` | Sections, colours, app shortcuts, the keyboard shortcut and a live preview | Rows in "Contents" with `settingsRows(in: .dropdownContents)`; groups above "Sections" |
| `.alerts` | A group for each `warningRule` | Groups below, for limits without an item (`LimitRow`) |
| `.options` | "Shortcuts", from `shortcuts` | Groups above; rows below one shortcut with `settingsRows(in: .shortcut(id:))` |

```swift
public func settingsSections(in tab: SettingsTab) -> AnyView? {
    tab == .options ? AnyView(<Name>SettingsView(preferences: preferences)) : nil
}
```

The view is `Section`s with the system's controls:

```swift
struct <Name>SettingsView: View {
    @Bindable var preferences: <Name>Preferences

    var body: some View {
        Section {
            Toggle(isOn: $preferences.showsDetails) {
                Text("Show details", bundle: .module)
            }
        }
    }
}
```

- Which tabs have something is asked when the modules are listed, not at each reading. Whether you return rows must not depend on a reading; what is in them may.
- Use the system's controls: `Toggle`, `SettingsPicker` (not a bare pop-up `Picker`), `SliderRow`, `LabeledContent`. Shared parts are in `GaugeUI/Settings`, such as `AddButton`, `RemoveButton`, `PermissionRow` and `LimitRow`; `ShortcutRow` is in `HotkeyKit`. A group's footer is a `Text` in `.secondary` with no font of its own.
- `SystemSettingsPage` opens a page of macOS's System Settings. Don't name the page in the text beside the button: its name changes from one macOS to the next.
- A switch in a row that draws the name itself is a `BareSwitch`, not a `Toggle` with `labelsHidden()`, which VoiceOver can read but not press.
- Put a saved order on what there is now with `ListOrder.arrange`, and things with names in order with `sortedByName`.
- A list the user reorders is a `ReorderableList` in Settings, which can stand in columns, or `DraggableRows` elsewhere. Give a dragged list actions too, such as Move Up and Move Down; `ReorderableList` does.
- A section's `note` is a line under its name on the Dropdown tab. It can link to another tab: `"Choose cities in [Options](tab:options)."`
- The preview draws your real `detailView` as a picture (`\.isPicture`). It starts your module first if nothing else runs it, and Welcome runs modules too, to show their readings. A module that acts rather than reads must not change anything just by being looked at: the app then calls `setReadOnly(true)` before `start`, and `setReadOnly(false)` once it is needed for real. Sound applies no saved volume or device until then. A module that only reads ignores it.

### Saved options

Put them in an `@Observable` `<Name>Preferences` with a `UserDefaults` it is given, as `KeepAwakePreferences` does. Each property saves itself in `didSet`.

```swift
@MainActor @Observable
final class <Name>Preferences {
    var showsDetails: Bool {
        didSet { defaults.set(showsDetails, forKey: "<id>.showsDetails") }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsDetails = defaults.flag(forKey: "<id>.showsDetails", default: true)
    }
}
```

Keys start with the feature's id and never change. A missing or unknown value reads as the default. If you replace a key that shipped, add a step to `SettingsMigration`; don't delete the old one, so an older version still finds it.

## 7. Shortcuts

Actions of the module (not "open the dropdown", which every module has) go in `shortcuts`, as `FeatureShortcut`s. The app lists them on Options and under General > Keyboard shortcuts. To name the keys in your own text, as Sound's Mic Mute notice does, implement `setShortcutTexts(_:)`.

## 8. History

A feature records nothing until it says what:

```swift
private var freshness = HistoryFreshness()

public var historyCharts: [HistoryChartSpec] { [<Name>Charts.usage] }

public func historyValues() -> [HistoryValue] {
    guard subscription != nil, model.status == .ok, let value = model.value,
        freshness.isFresh(model.sampleStamp)
    else { return [] }
    return [HistoryValue("<id>.usage", value)]
}
```

Each value is recorded once, and nothing after a failed read. Record only what is read with the dropdown closed: history adds no reads, and keeps no names, addresses or processes. Series keys never change. Feature modules don't import `HistoryKit`.

## 9. Texts

Gauge speaks eight languages: English in the code, and seven translations in the catalogs. So:

- Every text a person sees or VoiceOver says is in your catalog, with a `comment` that tells a translator where it appears and what it means ("Off" of what?). SwiftPM doesn't collect them: add each key by hand.
- In a view: `Text("Total", bundle: .module)`. Elsewhere: `LocalizedStringResource("Total", bundle: .<name>Feature)` or `String(localized: "Total", bundle: .module)`. `Text(verbatim:)` is for what is already formatted.
- One text with placeholders, never pieces glued together. Numbers of things get plural variations in the catalog.
- Numbers, dates and units come from the system's formats (`Formatters`, `FormatStyle`).
- Leave room for texts 40% longer, and use leading and trailing, never left and right. Where a text has little room, its comment says for how much: "Room for about 14 characters." The checks read that.

An entry in `Localizable.xcstrings`, under `"strings"`:

```json
"Usage history" : { "comment" : "Title of the graph in the dropdown." }
```

`scripts/lint.sh` compares each module's code with its catalog (`scripts/check-texts.py`) and fails on a text that is missing or no longer used, an entry without a comment, a number without plural forms, and an English value that differs from the code's. A string that reads like words and is none, such as a key of another program's report, says so with a `// not a text: why` comment.

You don't have to translate them: lint only warns about a missing translation, and the maintainers add those before a release. [CONTRIBUTING.md](../CONTRIBUTING.md#texts-and-translations) says how it works.

Every label, row and graph needs to read well aloud: see [ACCESSIBILITY.md](../ACCESSIBILITY.md).

## 10. Tests

Use Swift Testing with a fake reader. `GaugeTestSupport` has:

| Helper | For |
|---|---|
| `ReadScript` | What a fake reader returns: one answer after the other, values or failures. |
| `waitUntil { }` | Waits for something to have happened, not for a time. |
| `TestDefaults().defaults` | Settings in memory, for `<Name>Preferences` and `SettingsStore(defaults:)`. Never `UserDefaults(suiteName:)`, which writes to the Mac's preferences. |
| `HostedView(view)`, `HostedView(form:)` | A view, or settings sections, in a window that never shows: what VoiceOver would say (`try await resizeToFit()`, then `try await elements()`), pressing (`press()`), a picture. |
| `@Suite(.survivesRunLoopStops)`, `inOwnRunLoop` | Needed by any suite that presses an AppKit control; without them the run can end early and look green. |
| `ViewRenderer` | Pictures in light and dark. |
| `SavedSettings` | Settings as 1.7.0 saved them. |

These must exist:

- [ ] **Arithmetic and model**: a normal reading, failures (stale twice, then unavailable), recovery, and after failures nothing old on screen.
- [ ] **Monitor**: ids, items off or on by default; start, stop and opening read what they should, and closing ends it.
- [ ] **Each option**: its default, that it is saved under its key, and that it acts at once.
- [ ] **Each button and switch**: press it and check what changed.
- [ ] **Each state of the dropdown**: loading, ready, unavailable, hardware missing, warning.
- [ ] **Each colour** the user can change: it reaches what it colours.
- [ ] **History**: keys, nothing before the first value or after a failure, then the values.
- [ ] **Settings saved by an older version** still read, when there were any.
- [ ] **Real reader**: a smoke test. If it needs hardware a virtual machine lacks, tag it `.hardware` and skip it when `GAUGE_SKIP_HARDWARE=1`.

Wait for an event, not for a time: a test that fails on a busy Mac is a faulty test.

**Pictures.** Render the dropdown in each state, light and dark, with made-up readings, and look at them:

```swift
try ViewRenderer.write(<Name>DetailView(model: model, customization: nil), named: "<id>-dropdown", width: 320)
```

They are written when `GAUGE_RENDER_DIR` names a folder. Add `#Preview`s as `CPUDetailPreviews` does.

Then:

```sh
scripts/test-package.sh
scripts/lint.sh
xcodebuild -project App/Gauge.xcodeproj -scheme Gauge CODE_SIGNING_ALLOWED=NO test
```

and add a line to `CHANGELOG.md` under `[Unreleased]`.
