# Adding a feature

A feature is a self-contained module that adds one or more items to the menu bar and a popover with details. `CPUFeature` is the reference implementation and the walkthrough below; copy its layout. This guide describes what is in the code today. Read [ARCHITECTURE.md](ARCHITECTURE.md) first.

## Naming

For a feature called `<Name>` (for example `Memory`):

- SwiftPM module and folder: `<Name>Feature` (`Packages/GaugeKit/Sources/MemoryFeature`).
- The `Feature`-conforming class: `<Name>Monitor` (`MemoryMonitor`).
- Test module: `<Name>FeatureTests`.

## The edits

Adding a feature touches only the Swift package; the Xcode project never changes.

1. **A module folder** `Packages/GaugeKit/Sources/<Name>Feature/` (layout below).
2. **Package.swift** in `Packages/GaugeKit`: add the feature's target and test target, and add the feature to the `GaugeFeatures` target's dependencies.

   ```swift
   .target(
       name: "MemoryFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
       resources: [.process("Resources/Localizable.xcstrings")]),
   .testTarget(
       name: "MemoryFeatureTests", dependencies: ["MemoryFeature", "GaugeCore", "GaugeUI", "SystemKit"]),
   // ...
   .target(name: "GaugeFeatures", dependencies: ["GaugeUI", "CPUFeature", "MemoryFeature"]),
   ```

   A feature module never depends on another feature module, and needs no library product of its own: the app links `GaugeFeatures`, which pulls in every feature.
3. **The registry**, `Packages/GaugeKit/Sources/GaugeFeatures/FeatureRegistry.swift`: import the module and add one line to `makeAll()`. The order is the menu bar order.

   ```swift
   @MainActor public static func makeAll() -> [any Feature] {
       [CPUMonitor(), MemoryMonitor()]
   }
   ```

`GaugeFeaturesTests` then checks the new feature automatically: feature ids and menu bar item ids must be unique across the app, and every feature has at least one item.

## Module layout (CPUFeature as the template)

```
CPUFeature/
├── CPUMonitor.swift            the Feature-conforming class, its menu bar item and menu items
├── LocalizedStringResource+Module.swift  the `.cpuFeature` bundle helper (see Localization)
├── CPUPreferences.swift        the dropdown's options (@Observable, persisted, with onChange)
├── Reader/
│   ├── CPUReading.swift        CPUReading protocol, CPUSnapshot, SystemCPUReader (calls SystemKit)
│   └── CPULoadCalculator.swift pure functions: two snapshots -> load figures
├── Model/
│   └── CPUModel.swift          @MainActor @Observable state, history, status
├── Resources/
│   └── Localizable.xcstrings   the module's user-facing strings
└── Views/
    ├── CPUDetailView.swift     the dropdown: DropdownContainer, header, tiles
    ├── CPUCoresTile.swift      per-core bars (CPUCoreBar.bars is the pure layout)
    ├── CPUProcessesTile.swift  top processes
    ├── CPUSettingsView.swift   the feature's own rows in Settings
    └── CPUDetailPreviews.swift #Previews fed by a fake reader
```


Work through it in this order:

1. **Bundle helper.** Add `<Name>Feature/LocalizedStringResource+Module.swift` (copy `CPUFeature`'s) so strings outside views can name the module's bundle; see Localization.
2. **Reader.** Define a `Sendable` protocol (`CPUReading`) with one blocking `read` that returns an immutable snapshot `struct` and may throw. Provide a real implementation that calls `SystemKit`. If you need a new system call, add it to `SystemKit` (public API preferred; see [PRIVATE_APIS.md](PRIVATE_APIS.md) for private ones) and keep `IOKit` out of the feature module.
3. **Calculator.** Put all arithmetic (rates, percentages, ranking) in pure functions over snapshots, such as `cpuUsage(from:to:processLimit:)`. Handle counter wrap-around, zero elapsed time and mismatched shapes.
4. **Model.** A `@MainActor @Observable final class` holding the latest value, a `RingBuffer` for history and a `SampleStatus`. Expose `sample() async`. See "Threading" below.
5. **Views.** Build the dropdown from the shared GaugeUI parts (see "The dropdown" below). Render the model only; views never read the system. The menu bar needs no view of its own: the app renders every item with the shared `MenuBarLabel`.
6. **Preferences** (if the dropdown has options). A `@MainActor @Observable` class like `CPUPreferences`, backed by `UserDefaults`, with an `@ObservationIgnored var onChange` callback invoked from each property's `didSet`. The monitor owns it and assigns `onChange` to react to changes that affect sampling (for example turning per-process sampling on or off); views and the settings rows observe it directly. Copy this pattern.
7. **Monitor.** The class conforming to `Feature` that wires it together.

## The `Feature` contract

`Feature` is `@MainActor`, class-bound, and defined in `GaugeUI`. It uses `AnyView` (not associated types) so the app can hold `[any Feature]`.

| Member | Meaning |
|---|---|
| `static var id: FeatureID` | Stable identifier, for example `"cpu"`. |
| `static var displayName: LocalizedStringResource` | Name shown in Settings. |
| `static var symbolName: String` | An SF Symbol name for the Settings sidebar row (`"cpu"`). |
| `static var tint: Color` | Colour of that row's tile. Defaults to grey. |
| `static var summary: LocalizedStringResource` | One sentence saying what the feature is for: the help tag of its sidebar row, which VoiceOver reads too. Defaults to empty, but every registered feature needs one (`FeatureRegistryTests`). |
| `var isAvailable: Bool` | `false` hides the feature entirely, for example no battery on a Mac mini. |
| `var menuBarItems: [MenuBarItem]` | One or more items; all of them open this feature's `detailView`. |
| `var detailView: AnyView` | Popover content: a `DropdownContainer`. |
| `func settingsSections(in tab: SettingsTab) -> AnyView?` | Optional. Whole groups of your own on a tab of your Settings page (see [Settings](#settings)). Defaults to `nil`. |
| `func settingsRows(in group: SettingsRowGroup) -> AnyView?` | Optional. Rows of your own inside a group the app builds (see [Settings](#settings)). Defaults to `nil`. |
| `var relatedModules: [RelatedModule]` | Optional. Other modules the dropdown shows one line of, each as one of its sections. A dropdown reaches them through `\.relatedModules`, never by importing them. Defaults to none. |
| `var relatedValue: String?` | Optional. The value other modules show for this one, such as "17%". While a dropdown with that line is open the app keeps the feature started, even with nothing in the menu bar: whenever it is started it must read what the value needs. Defaults to `nil`. |
| `var menuItems: [DropdownMenuItem]` | Commands under the tiles, such as "Open Activity Monitor". Defaults to none. The app appends its own "Gauge Settings". |
| `var dropdownCustomization: DropdownCustomization?` | The dropdown's sections, colours and apps row, which the user arranges on the Dropdown tab (see [Sections and colours](#sections-and-colours)). Defaults to `nil`: no Dropdown tab. |
| `var historyCharts: [HistoryChartSpec]` | Optional. The charts the history window shows for this feature. Defaults to none. |
| `func historyValues() -> [HistoryValue]` | Optional. The values to record this tick. Defaults to none. |
| `func start(sampler:)` / `stop()` | Begin and end sampling. |
| `func detailDidOpen()` / `detailDidClose()` | Popover visibility. |
| `var startsWhilePaused: Bool` | Optional. `true` for a feature that acts rather than monitors (Keep Awake), so it starts even while monitoring is paused. Defaults to `false`: it waits for resume. |

### Lifecycle

The app (`StatusBarController`) drives the lifecycle; do not start sampling in `init`.

- **`isAvailable`** is read each time the app reloads its status items (at launch and whenever settings change) and when the Settings window lists features. It must be cheap, side-effect free and, in practice, stable for the process lifetime. An unavailable feature is never started and has no items.
- **`start(sampler:)`** is called when somebody needs the feature: one of its items becomes visible, it has an alert or a reading in Combined, or a dropdown or its picture in Settings shows it or a line about it. It isn't called again until after `stop()`. Subscribe with `sampler.subscribe { ... }` and keep the returned `SamplerSubscription`. Calling `start` twice must replace the old subscription, not stack a second one.
- **Show data promptly.** In `start(sampler:)`, reset the model's previous snapshot and take one sample right away (`Task { await model.sample() }`); without the reset the first value after a `stop()` would be averaged over the whole pause. Do the same in `detailDidOpen()`. `CPUMonitor` does both; `CPUModel` also drops a snapshot taken less than `minimumInterval` (250 ms) after the previous one, because such a short interval cannot be measured reliably.
- **`stop()`** is called when nobody needs it any more. Cancel and release the subscription so no further reads happen, and have the model forget its last readings (`CPUModel.clear()`): shown again much later they would look current. A read still in flight is dropped by the model's `SampleGate`.
- **`detailDidOpen()`** is called after the popover has been shown, and **`detailDidClose()`** after it has closed (`NSPopoverDelegate.popoverDidShow` / `popoverDidClose`). Use them to switch expensive work on and off (`CPUMonitor` turns per-process sampling on only while the popover is open). If an item is removed while its popover is open, `detailDidClose()` is still called. A popover exists only for a feature with visible items, so the feature has already been started; several views can show one feature at once, so keep a `DetailOpenCount` (`GaugeCore`): call `open()` in `detailDidOpen()`, and end the work in `detailDidClose()` only when `close()` returns true. What `detailDidOpen()` does must be safe to repeat.
- Everything above happens on the main actor.

### IDs and keys

- `FeatureID` and every `MenuBarItem.id` must be **unique across the whole app and stable forever**. They are persisted: item ids become `UserDefaults` keys (the full list is under "Settings keys" in [ARCHITECTURE.md](ARCHITECTURE.md#settings-keys)) and the status item autosave name `gauge.<id>`. Renaming an id silently resets the user's choices. Use short lowercase ids (`"cpu"`).
- A feature that contributes several items (for example temperature and fans) gives each its own id; each item has its own `reading`.

### `MenuBarItem` and `MenuBarReading`

A feature never draws its own menu bar label. A `MenuBarItem` describes *what* to show; the shared `MenuBarLabel` (wrapped by `LiveMenuBarLabel`, which re-reads the item and the user's `MenuBarOptions` as they change) decides *how*, so every feature renders every style identically. `MenuBarStyle.standard` has the six styles every item offers unless it says otherwise: `value` ("Symbol & Value", raw value unchanged), `labelValue`, `graph`, `ring`, `bar` and `histogram`. `text` (the value alone) and `stack` (a pair's two texts without arrows) are only for items that list them.

```swift
MenuBarItem(
    id: "cpu", title: Self.displayName, caption: Self.displayName,
    summary: LocalizedStringResource("Total processor load across all cores.", bundle: .cpuFeature),
    symbolName: Self.symbolName, tint: .blue, defaultEnabled: true,
    widestValueText: Formatters.percent(1),
    warningRule: .fullness(margin: 0.05),
    formatThreshold: { Formatters.percent($0) }
) { [model] in
    MenuBarReading(valueText: ..., fraction: ..., history: ..., historyRange: 0...1, warningValue: ...)
}
```

Field meanings are in [ARCHITECTURE.md](ARCHITECTURE.md#gaugeui-parts). What to remember:

- **The first `supportedStyles` entry is the default**; list others than `.standard` only when some make no sense.
- `styleNames` renames a style for one item ("Speed"), `sameDrawing` names a style that looks exactly like another so Settings offers it once, and `presentedUnder` puts an item's styles in another item's grid. `StyleChoices` applies all three. They change only what Settings lists, never what is saved.
- A reading keeps the last 300 samples of `history`. Work out a `historyRange` from `MenuBarReading.recent(_:)`, not from the longer live buffer.
- `widestValueText` must be at least as wide as "—", or the width will change when the value goes missing.
- `warningRule` is `nil` for items with no meaningful limit (see "Warning rules" below).
- Read the `@Observable` model inside the `reading` closure so the label stays live, and capture the model, not `self`.
- Non-essential features should set `defaultEnabled: false`.
- Menu bar content is template-style (the menu bar's foreground colour); the only colour is the warning red.

### Missing values

There is one rule: text shows the em dash "—", and graphs and meters stay in place (so the menu bar does not jump) but dim. `MenuBarLabel` does this for you from `MenuBarReading.isAvailable`. In the dropdown, `HistorySection(loadState:)` dims its graph and tiles show "—" only when a read failed. While no data has arrived yet (for example the first CPU sample, which is only a baseline) tiles show a spinner instead (`LoadStateView`), `DropdownHeader(isLoading:)` shows a spinner in the value's place and legend values are empty; derive this with `LoadState(status:hasData:)`. Count data as present only once it is real: CPU's process list is ready only after a process sample has been compared with a baseline that also had processes (`CPUModel.hasProcessSample`), so opening the popover never flashes "No processes to show".

The model exposes a property that is `nil` when `status == .unavailable` (`CPUModel.displayedLoad`), and views derive everything from it. `GaugeUI/UnavailableStyle.swift` holds the shared `dimmedWhenUnavailable(_:)` modifier.

## The dropdown

Every popover is a `DropdownContainer` (320 pt wide, as tall as its content, capped at the screen's visible height, after which the tiles scroll under the pinned header). Build yours in this order, as `CPUDetailView` does:

1. **Container.** `DropdownContainer { header } content: { tiles }`. The app injects the screen's visible height through `\.dropdownVisibleHeight`, which caps its height. Previews fall back to the main screen.
2. **Header.** `DropdownHeader(title:context:value:unit:)`: feature name, a context line (CPU: chip name and core count) and the big value. For two headline numbers use the `values: [StackedValue]` initialiser.
3. **Graph tile.** `Tile(title: nil) { HistoryChart(...) }`, plus a `LegendRow` of `LegendItem`s beneath it (a `LegendItem` colour is optional). Use `MirroredChart` for paired up/down series such as download and upload.
4. **One or two detail tiles.** `Tile(title:qualifier:)` with your own content, such as `CPUCoresTile` or `CPUProcessesTile`. A list of processes is a `ProcessSection`, fed by `ProcessDirectory`, so it groups by app and offers the same actions as the others (see [Process lists](ARCHITECTURE.md#process-lists)). Keep layout maths in pure, tested functions (`CPUCoreBar.bars`), and let a `visibleTiles`-style helper decide which tiles the preferences turn on.
5. **Command.** Return a `DropdownMenuItem` from `menuItems`, such as "Open Activity Monitor". The app shows only the first: as the button at the left of the title bar, and as a line of the items' right-click menu. The optional `shortcut: KeyboardShortcut?` is bound while the dropdown is open. End a title with "…" if it opens another window or app.

Tiles must not add their own shadows, borders or backgrounds; `Tile` supplies the quaternary fill, corner radius and padding.

### Sections and colours

To let users show, hide and reorder tiles and change colours, describe them in a `<Name>Dropdown` enum (see `CPUDropdown`): one `DropdownSection` per tile, in today's order, ending with `DropdownSection.apps`; one `DropdownColorWell` per graph colour drawn from `GaugeColor`, plus `.sectionTitles`; and the default apps row. Create the `DropdownCustomization` in the monitor's `init` and return it from `dropdownCustomization`. In the detail view, give `TileKind` the section ids as raw values, filter `customization.visibleSectionIDs` through a `visibleTiles` helper that still leaves out tiles with nothing to show, render `.apps` as `DropdownAppsTile`, set `.environment(\.dropdownPalette, ...)` on the container, and read colours with `palette.color(well)`. Section ids and well ids are saved, so never change them once shipped. A feature without a customization gets no Dropdown tab.

A `DropdownSection` can have a `note`, a line below its name on that tab. It can link to another tab of your page in Markdown, with the tab's raw value: `"Choose cities and time zones in [Options](tab:options)."`

### Colour per meaning

Use `GaugeColor`, never a custom colour. Each name maps to a system colour:

| Colour | `GaugeColor` names |
|---|---|
| `.blue` | `userLoad`, `memoryApp`, `download`, `capacity` |
| `.red` | `systemLoad`, `upload` |
| `.cyan` | `efficiencyCores` |
| `.green` | `memoryUsed`, `battery`, `diskRead` |
| `.orange` | `temperature`, `diskWrite`, `memoryWired` |
| `.purple` | `memoryCompressed` |

### Previews

Give each dropdown a `#Preview` (see `CPUDetailPreviews.swift`) fed by a fake reader, covering the normal, unavailable and many-core or small-screen cases, so layout and Light/Dark can be checked in Xcode without running the app.

## Settings

Every module has one page with up to four tabs. A tab with nothing on it isn't shown. The app builds what every module has; you add only what is yours, in two ways:

- **Whole groups**, from `settingsSections(in:)`. Return `Section`s, without a `Form`.
- **Rows in a group the app builds**, from `settingsRows(in:)`. Return bare rows: `Toggle`s, `SettingsPicker`s (not bare `Picker`s) and `LabeledContent`s. Each top-level view, including each view a `ForEach` expands into, becomes one row, so don't wrap them in a `Section` or stack.

| Tab | From the app, in this order | Yours |
|---|---|---|
| `.menuBar` | The menu bar as it looks now, "Shown in the menu bar", "Style", "Options for <item>" | Rows of one item at the end of "Options for <item>": `settingsRows(in: .itemOptions(itemID:))`; while the item isn't in the menu bar they are a group with its name. Groups below: `settingsSections(in: .menuBar)`. |
| `.dropdown` | "Sections", "Contents" (colours, app shortcuts), the shortcut, and the live preview | Groups **above** "Sections": `settingsSections(in: .dropdown)`. Rows at the top of "Contents", such as how many processes: `settingsRows(in: .dropdownContents)`. |
| `.alerts` | One group for each limit (`warningRule`) | Groups below: `settingsSections(in: .alerts)`. |
| `.options` | "Shortcuts", from `shortcuts` | Groups above: `settingsSections(in: .options)`. Rows below one of the shortcuts, such as what it moves between: `settingsRows(in: .shortcut(id:))`. |

Good to know:

- `itemID` is the id of the item Settings lists. An item `presentedUnder` another one has the other one's rows.
- Which tabs have something is asked when the app lists the modules, at launch and whenever your `menuBarItems` change, not at each reading. So whether you return rows must not depend on a reading. What is in them can.
- The preview shows your real `detailView` as a picture (`\.isPicture`). It calls `detailDidOpen()` and `detailDidClose()` like a dropdown, also while your dropdown is open: count them with `DetailOpenCount`. Follow the pointer with `HoverTracker`, which keeps quiet in a picture, or read `\.isPicture` yourself; `allowsHitTesting(false)` doesn't stop AppKit.

Shared parts in `GaugeUI/Settings`: `SettingsPicker`, `SliderRow`, `LimitRow` (a limit without a menu bar item), `ProcessOptionsRows` with `ProcessListPreferences`, `PermissionRow`, `ReorderableList` with `AddButton` and `RemoveButton`, `BareSwitch` (a switch whose name the row shows itself), `ColorWell`, `AppPicker`, and `PicturePicker` for choosing a look from pictures of it. `ShortcutRow` is in `HotkeyKit`. `SystemSettingsPage` opens a page of System Settings. A group's footer is a `Text` with `.foregroundStyle(.secondary)` and no font: it has macOS's own size.

## History

History is optional. A feature opts in by implementing `historyValues()` and `historyCharts`; the default for both is empty, so a feature without them records nothing. See [ARCHITECTURE.md](ARCHITECTURE.md#history) for how it is stored. Feature modules never import `HistoryKit`.

1. **Declare `historyCharts`.** One `HistoryChartSpec` per chart in the history window. Each names the series keys it draws and how to scale and format them (for paired up/down series, use the mirrored layout).
2. **Implement `historyValues()`.** Return `HistoryValue`s only when the model has a fresh, OK sample since the last call. Use `sampleStamp` and `HistoryFreshness` to tell. A failed read must record nothing, not repeat the last value.
3. **Choose stable series keys.** `<item>.<name>`, for example `network.upload`. Never change a key once shipped, as with settings keys.
4. **Record only what the closed dropdown already reads.** History must add no system reads. Do not record values that need a permission or an open dropdown (the Wi-Fi name, the public address, process lists).
5. **Show history in the graph.** Draw the graph with `HistorySection`: its range menu offers the recorded history beside the last ten minutes.
6. **Write the four standard tests.** Keys are stable and unique; `historyValues()` returns nothing before the first sample; it returns nothing for a stale or failed read; it returns the expected values after a fresh one.

## Warning rules

A `WarningRule` gives the comparison (`.above` or `.below`), the slider range and step, the default threshold and on/off state, and the `margin`: how far back inside the limit the value must come before the warning turns off, in the value's own unit. Make it a little wider than the value's usual wobble from one reading to the next, and say why in a comment; a rule without a slider (`WarningRule.onOff`) needs none. `FeatureRegistryTests` fails for a slider rule without a margin. To let an item turn red, set `warningRule` on the `MenuBarItem` (in the units `warningValue` uses), set `warningValue` in the reading, and pass a `formatThreshold` for the slider label. The label turns system red only when the rule is enabled and the value is at or past the threshold, or has not yet come back by the margin, never while unavailable. A `nil` `warningValue` means the value is missing and leaves what was known of the item as it is; when there is a value but nothing to warn about, such as a low battery that is plugged in, set `warningApplies` to `false` as well, which ends the warning. Settings shows the toggle and slider and persists them; you write no UI for it.

Every item with a `warningRule` also gets "Notify Me" in Settings: a notification when its value stays past the same limit for 30 seconds ("CPU at 96%", "Above your 90% limit for 30 seconds."). It is built from the item's `title`, `warningValue` and `formatThreshold`, so check that those read well together. A rule without a slider has no limit to name: set `alertReason`, a whole sentence such as "Memory pressure has been high for 30 seconds." (`FeatureRegistryTests` fails without it). An alert keeps your feature running with nothing in the menu bar. If the feature skips a read that no item shows, as CPU does for the GPU, also read it while `settings.alertEnabled(itemID:)` is on for that item, but leave it out of `historyValues()`: history keeps only what the menu bar shows.

## Threading

- Models and `Feature`s are `@MainActor`. Never block the main actor.
- Do the blocking read off the main actor and assign the result back on it, as `CPUModel` does:

  ```swift
  switch await readInBackground({ [reader] in try reader.read(...) }) {
  case .success(let snapshot): record(snapshot)
  case .failure(let error): status = failures.failure(error, hasValue: previous != nil || load != nil)
  }
  ```

  The snapshot is a `Sendable` value type; the model then updates its state on the main actor.
- Ignore out-of-order results (compare timestamps) and keep the last good value when a read fails: `FailureCounter` (`GaugeCore`) turns failures into `.stale`, and into `.unavailable` after three in a row or without a value to keep, and logs the change.

## Localization

User-facing strings live in the module's own String Catalog, `Sources/<Name>Feature/Resources/Localizable.xcstrings`, declared in `Package.swift` as `resources: [.process("Resources/Localizable.xcstrings")]` (the package sets `defaultLocalization: "en"`). A plain `Text("Total")` would look in the app's catalog instead, so always pass the module bundle:

```swift
Text("Total", bundle: .module)
Text("Core \(index + 1)", bundle: .module)                 // catalog key "Core %lld"
.accessibilityLabel(Text("CPU history", bundle: .module))
public static let displayName = LocalizedStringResource("CPU", bundle: .cpuFeature)
```

`LocalizedStringResource` has no `.module` shorthand, so each feature defines its bundle once in `LocalizedStringResource+Module.swift`:

```swift
extension LocalizedStringResource.BundleDescription {
    static var memoryFeature: Self { .atURL(Bundle.module.bundleURL) }
}
```

This includes accessibility labels and Swift Charts value labels. Use `Text(verbatim:)` for symbols such as "—". SwiftPM does not extract keys automatically: add each new key to the catalog by hand (or open the catalog in Xcode).

## Logging

Use the shared logger, with your feature id as the category, and log only status changes, not every tick:

```swift
private let logger = Log.logger(category: "cpu")
logger.error("CPU read failed: \(String(describing: error), privacy: .public)")
```

Mark values `privacy: .public` only when they contain nothing personal.

## Native look

The app must look like a first-party Apple utility:

- Use standard SwiftUI controls (`Toggle`, `List`, `Chart`). In settings rows, use `SettingsPicker` instead of a bare pop-up `Picker`; the page is a grouped `Form` (see [Settings](#settings)).
- Use SF Symbols for every icon, system fonts and text styles, and semantic colors and materials (`.primary`, `.secondary`, `.tint`, `Color(nsColor: .controlAccentColor)`).
- No custom colors (dropdown colours come from `GaugeColor`), gradients, hand-drawn controls or bespoke chrome. Light and Dark mode, accent color and accessibility settings then work automatically.
- Give every label and graph an accessibility label and value.
- Format numbers, percentages and bytes with Foundation format styles (see `Formatters` in `GaugeCore`), not hand-written string code.

## Tests

Mirror `CPUFeatureTests`. Use Swift Testing and a fake reader (`Tests/CPUFeatureTests/Support/FakeCPUReader.swift`).

- [ ] **Calculator** (pure functions): normal case; counters that wrapped; zero elapsed time; mismatched shapes (cores or items appearing and disappearing); items that appear or exit between snapshots; a counter that goes backwards; result limits and ordering.
- [ ] **Model**: the first sample is only a baseline; the second produces a value; a failure marks `.stale` and repeated failures `.unavailable`; a failure before any success is `.unavailable`; recovery after failures; history is bounded by capacity; an out-of-order snapshot is ignored; options such as `includeProcesses` reach the reader.
- [ ] **Monitor**: `id`, `symbolName` and the items' ids and styles are as expected; `detailDidOpen()` and `detailDidClose()` toggle the expensive work and opening samples at once; `start(sampler:)` samples immediately from a fresh baseline and on ticks, and `stop()` really unsubscribes.
- [ ] **Real reader**: a smoke test asserting plausible values. If it needs hardware a CI virtual machine lacks (SMC, HID sensors), tag it `.hardware` and guard it with `.enabled(if: !skipHardware)`; copy `Tests/SystemKitTests/Support/Hardware.swift` for both. CI sets `GAUGE_SKIP_HARDWARE=1`.

Wait on conditions with a polling helper rather than fixed sleeps. Then run:

```sh
scripts/test-package.sh
scripts/lint.sh
```

and add a line to `CHANGELOG.md` under `[Unreleased]`.
